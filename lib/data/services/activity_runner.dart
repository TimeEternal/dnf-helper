import 'dart:math';

import 'package:uuid/uuid.dart';

import '../../domain/models/account_models.dart';
import '../../domain/models/activity_models.dart';
import '../../domain/models/run_models.dart';
import 'ams_engine.dart';
import 'chronicle_engine.dart';
import 'direct_http_client.dart';

const _uuid = Uuid();
final _rand = Random();

class CancelToken {
  bool _cancelled = false;
  bool get isCancelled => _cancelled;
  void cancel() => _cancelled = true;
}

typedef LogEventCallback = void Function(RunLogEvent event);
typedef ProgressCallback = void Function(
  int completedSteps,
  int totalSteps,
  String currentActivity,
);

int _computeDelayMs(int minMs, int maxMs, int? overrideMs) {
  if (overrideMs != null && overrideMs >= 0) return overrideMs;
  final low = max(0, min(minMs, maxMs));
  final high = max(low, maxMs);
  if (low == high) return low;
  return low + _rand.nextInt(high - low + 1);
}

RunLogLevel _levelFromOutcome(StepOutcome outcome) => switch (outcome) {
      StepOutcome.success => RunLogLevel.success,
      StepOutcome.alreadyClaimed ||
      StepOutcome.notQualified ||
      StepOutcome.skipped =>
        RunLogLevel.info,
      StepOutcome.rateLimited => RunLogLevel.warn,
      StepOutcome.authExpired || StepOutcome.error => RunLogLevel.error,
    };

Future<RunSummary> runActivitiesBatch({
  required AccountProfile account,
  required List<ActivityConfig> activities,
  required AppSettings settings,
  required FetcherFn fetcher,
  required CookieResolver cookieResolver,
  RoleQueryProvider? roleProvider,
  Future<AccountProfile?> Function()? onRefreshHelperAuth,
  LogEventCallback? onLog,
  ProgressCallback? onProgress,
  SleepFn? sleep,
  CancelToken? cancelToken,
  DateTime? now,
}) async {
  final currentNow = now ?? DateTime.now();
  final runId = _uuid.v4();
  final startedAt = currentNow.toIso8601String();
  final delay = sleep ?? Future<void>.delayed;
  final results = <StepExecutionResult>[];
  final allRewards = <String>[];
  var authExpired = false;
  var activeAccount = account;
  var helperRefreshed = false;

  void emit({
    required RunLogLevel level,
    required String message,
    String? activityName,
    String? stepName,
    StepExecutionResult? result,
  }) {
    onLog?.call(
      RunLogEvent(
        runId: runId,
        level: level,
        timestamp: DateTime.now().toIso8601String(),
        activityName: activityName,
        stepName: stepName,
        message: message,
        result: result,
      ),
    );
  }

  final expiredSkipped = activities
      .where((a) => a.enabled && a.isExpiredAt(currentNow))
      .toList();
  final enabledActivities = activities
      .where((a) => a.enabled && !a.isExpiredAt(currentNow))
      .toList();
  final totalStepsPlanned = enabledActivities.fold<int>(
    0,
    (acc, a) => acc + a.steps.where((s) => s.enabled).length,
  );
  var completedSteps = 0;

  if (expiredSkipped.isNotEmpty) {
    emit(
      level: RunLogLevel.info,
      message:
          '已跳过 ${expiredSkipped.length} 个已到期活动：${expiredSkipped.map((a) => a.name).join('、')}',
    );
  }

  emit(
    level: RunLogLevel.info,
    message:
        '开始执行任务批次：共 ${enabledActivities.length} 个已启用活动（账号：${account.uin ?? '未登录'}）',
  );

  outer:
  for (var actIdx = 0; actIdx < enabledActivities.length; actIdx++) {
    final activity = enabledActivities[actIdx];
    if (cancelToken?.isCancelled == true) {
      emit(level: RunLogLevel.warn, message: '任务已被用户中止');
      break;
    }

    final enabledSteps = activity.steps.where((s) => s.enabled).toList();
    if (enabledSteps.isEmpty) {
      emit(
        level: RunLogLevel.info,
        activityName: activity.name,
        message: '跳过：该活动下没有启用的步骤',
      );
      continue;
    }

    emit(
      level: RunLogLevel.info,
      activityName: activity.name,
      message: '进入活动【${activity.name}】，共 ${enabledSteps.length} 个步骤',
    );

    for (var idx = 0; idx < enabledSteps.length; idx++) {
      if (cancelToken?.isCancelled == true) {
        emit(level: RunLogLevel.warn, message: '任务已被用户中止');
        break outer;
      }

      final step = enabledSteps[idx];
      final maxRetries = step.maxRetries ?? settings.defaultMaxRetries;
      StepExecutionResult? finalResult;

      for (var attempt = 0; attempt <= maxRetries; attempt++) {
        if (attempt > 0) {
          final backoffMs = 1500 * attempt;
          emit(
            level: RunLogLevel.warn,
            activityName: activity.name,
            stepName: step.name,
            message: '触发频控/繁忙，${backoffMs}ms 后进行第 $attempt 次重试...',
          );
          await delay(Duration(milliseconds: backoffMs));
        }

        var res = await executeActivityStep(
          account: activeAccount,
          activity: activity,
          step: step,
          fetcher: fetcher,
          cookieResolver: cookieResolver,
          roleProvider: roleProvider,
          sleep: delay,
          onSubLog: (level, message) {
            emit(
              level: level,
              activityName: activity.name,
              stepName: step.name,
              message: message,
            );
          },
        );
        if ((step.kind == StepKind.chronicle ||
                step.kind == StepKind.helperAct) &&
            res.outcome == StepOutcome.authExpired &&
            !helperRefreshed &&
            onRefreshHelperAuth != null) {
          helperRefreshed = true;
          emit(
            level: RunLogLevel.info,
            activityName: activity.name,
            stepName: step.name,
            message: '检测到 DNF 助手短期 token 失效，正在使用 90 天 QQ 授权无感自动续期...',
          );
          final refreshedAccount = await onRefreshHelperAuth();
          if (refreshedAccount != null) {
            activeAccount = refreshedAccount;
            emit(
              level: RunLogLevel.success,
              activityName: activity.name,
              stepName: step.name,
              message: 'DNF 助手无感续期成功，正在自动重试当前编年步骤...',
            );
            res = await executeActivityStep(
              account: activeAccount,
              activity: activity,
              step: step,
              fetcher: fetcher,
              cookieResolver: cookieResolver,
              roleProvider: roleProvider,
              sleep: delay,
              onSubLog: (level, message) {
                emit(
                  level: level,
                  activityName: activity.name,
                  stepName: step.name,
                  message: message,
                );
              },
            );
          }
        }
        finalResult = res;

        if (res.outcome != StepOutcome.rateLimited || attempt == maxRetries) {
          break;
        }
      }

      completedSteps++;
      onProgress?.call(completedSteps, totalStepsPlanned, activity.name);

      if (finalResult != null) {
        results.add(finalResult);
        allRewards.addAll(finalResult.rewards);

        emit(
          level: _levelFromOutcome(finalResult.outcome),
          activityName: activity.name,
          stepName: step.name,
          message: '[${finalResult.outcome.wireValue}] ${finalResult.message}',
          result: finalResult,
        );

        if (finalResult.outcome == StepOutcome.authExpired) {
          final isLegacyDaoju = activity.id == 'live-dnf-daoju-judou' ||
              (step.kind == StepKind.ams &&
                  step.ams?.sServiceType.toLowerCase() == 'djc');
          if (!isLegacyDaoju) {
            authExpired = true;
          }
          if (settings.stopOnAuthExpired) {
            emit(
              level: RunLogLevel.warn,
              activityName: activity.name,
              message: isLegacyDaoju
                  ? '活动【${activity.name}】需老版道聚城传统 skey 登录态，已跳过（不影响主通道活动）。'
                  : '活动【${activity.name}】登录态失效，跳过该活动剩余步骤并继续其他独立通道活动。',
            );
            break;
          }
        }
      }

      final isLastOverall =
          idx == enabledSteps.length - 1 && actIdx == enabledActivities.length - 1;
      if (!isLastOverall) {
        final delayMs =
            _computeDelayMs(settings.minDelayMs, settings.maxDelayMs, step.delayMs);
        if (delayMs > 0) {
          await delay(Duration(milliseconds: delayMs));
        }
      }
    }
  }

  final finishedAt = DateTime.now().toIso8601String();
  final summary = RunSummary(
    runId: runId,
    startedAt: startedAt,
    finishedAt: finishedAt,
    accountUin: account.uin,
    totalSteps: results.length,
    successCount: results.where((r) => r.outcome == StepOutcome.success).length,
    alreadyClaimedCount:
        results.where((r) => r.outcome == StepOutcome.alreadyClaimed).length,
    notQualifiedCount:
        results.where((r) => r.outcome == StepOutcome.notQualified).length,
    errorCount: results
        .where(
          (r) =>
              r.outcome == StepOutcome.error ||
              r.outcome == StepOutcome.rateLimited ||
              r.outcome == StepOutcome.authExpired,
        )
        .length,
    authExpired: authExpired,
    rewards: allRewards,
    results: results,
  );

  emit(
    level: summary.errorCount > 0 ? RunLogLevel.warn : RunLogLevel.success,
    message:
        '执行完成：成功 ${summary.successCount}，已领 ${summary.alreadyClaimedCount}，资格不足 ${summary.notQualifiedCount}，失败 ${summary.errorCount}',
  );

  return summary;
}
