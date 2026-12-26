import '../../domain/models/activity_models.dart';

const List<DnfPresetPortal> kDnfPresetPortals = [
  DnfPresetPortal(
    name: 'DNF 福利嘉年华 (12.23止)',
    description: 'WeGame 嘉年华：见面礼、每日分享、游园会任务硬币与抽奖',
    url: 'https://dnf.qq.com/cp/a20261102wegame/index.html',
    category: '官网活动',
    expiresAt: '2026-12-23',
  ),
  DnfPresetPortal(
    name: '嘉年华官网活动 (1.6止)',
    description: '2026 嘉年华官网签到、每日活跃好礼与累抽奖励',
    url: 'https://dnf.qq.com/cp/celebration/index.html',
    category: '官网活动',
    expiresAt: '2027-01-06T18:00:00+08:00',
  ),
  DnfPresetPortal(
    name: '井盖杯挑战赛 (12.27止)',
    description: '井盖杯每日/每周任务经验与等级奖励',
    url: 'https://dnf.qq.com/cp/a20261126covers/index.html',
    category: '官网活动',
    expiresAt: '2026-12-27',
  ),
  DnfPresetPortal(
    name: '心悦嘉年华 (12.23止)',
    description: '心悦每日通关太初之路获幸运币抽奖',
    url:
        'https://act.xinyue.qq.com/tgclub/act/a6f3873f0b9f4413281172a59c288c8ec/index.html?closeTgclubTopBar=1',
    category: '心悦',
    expiresAt: '2026-12-23',
  ),
  DnfPresetPortal(
    name: '心悦赏光杯 (12.25止)',
    description: '心悦每日签到与任务抽奖',
    url:
        'https://act.xinyue.qq.com/tgclub/act/a7877647d51d64ca89201267262319f7c/index.html?closeTgclubTopBar=1',
    category: '心悦',
    expiresAt: '2026-12-25',
  ),
  DnfPresetPortal(
    name: '心悦特权专区 (长期)',
    description: '心悦每日/每周/月礼包与成就点',
    url: 'https://act.xinyue.qq.com/act/a20231103dnf/index.html',
    category: '心悦',
  ),
  DnfPresetPortal(
    name: '神迹冒险家见面礼 (12.29止)',
    description: 'QQ 频道/机器人专属任务与抽奖',
    url:
        'https://act.gbot.qq.com/gbot/act/a28ce67a73a8847e6ac715be7ae1b1a74/index.html',
    category: '联动活动',
    expiresAt: '2026-12-29',
  ),
  DnfPresetPortal(
    name: '卡赞联动奖励 (12.31止)',
    description: '预约卡赞领取 DNF 联动称号宠物与疲劳药',
    url: 'https://kazan.qq.com/act/a20251210milestone/',
    category: '联动活动',
    expiresAt: '2026-12-31',
  ),
  DnfPresetPortal(
    name: 'DNF × START (长期)',
    description: 'START 云游戏每日占卜抽奖',
    url:
        'https://my.start.qq.com/act/my_activity_v2/?group_id=7&act_id=320&ts=2026072310#/index',
    category: '联动活动',
  ),
  DnfPresetPortal(
    name: '道聚城聚豆 (长期)',
    description: '道聚城每日签到领聚豆',
    url: 'https://daoju.qq.com/mall/judou.shtml?sBizCode=dnf',
    category: '道聚城',
  ),
  DnfPresetPortal(
    name: 'DNF 助手专栏订阅 (长期)',
    description: '订阅全部 6 个专栏领取黑钻深渊票',
    url:
        'https://dzhu.qq.com/fe/dnf/column-subscribtion/dz_share/dz_5gjp1z9o5igv/?share=1&subGameId=10014&fromSource=3&gameId=1006',
    category: 'DNF助手',
  ),
];

List<DnfPresetPortal> activePresetPortals([DateTime? now]) {
  final current = now ?? DateTime.now();
  return kDnfPresetPortals.where((p) => !p.isExpiredAt(current)).toList();
}

List<ActivityConfig> createBuiltinActivities(String now) {
  const x6m5 = 'https://x6m5.ams.game.qq.com/ide/';
  const commIde = 'https://comm.ams.game.qq.com/ide/';

  return [
    ActivityConfig(
      id: 'live-dnf-a20261102wegame',
      name: 'WeGame 嘉年华 · DNF福利嘉年华 (12.23止)',
      description: '自动绑定默认角色，完成每日分享、见面礼、游园会任务 1~6 硬币及每日幸运抽奖。',
      category: '官网活动',
      url: 'https://dnf.qq.com/cp/a20261102wegame/index.html',
      enabled: true,
      expiresAt: '2026-12-23',
      createdAt: now,
      updatedAt: now,
      steps: const [
        ActivityStep(
          id: 'wg-auto-bind',
          name: '自动检查并绑定默认角色',
          kind: StepKind.ideBind,
          ideBind: IdeBindStepConfig(
            endpoint: x6m5,
            queryChartId: '643216',
            queryToken: 'Eryceg',
            commitChartId: '643217',
            commitToken: 'GFcG5n',
            referer: 'https://dnf.qq.com/cp/a20261102wegame/index.html',
          ),
        ),
        ActivityStep(
          id: 'wg-daily-share',
          name: '每日分享活动上报',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: x6m5,
            iChartId: '643242',
            iSubChartId: '643242',
            sIdeToken: 'duoztk',
            referer: 'https://dnf.qq.com/cp/a20261102wegame/index.html',
          ),
        ),
        ActivityStep(
          id: 'wg-welcome-gift',
          name: '领取嘉年华惊喜见面礼',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: x6m5,
            iChartId: '643238',
            iSubChartId: '643238',
            sIdeToken: '7MS7bL',
            referer: 'https://dnf.qq.com/cp/a20261102wegame/index.html',
          ),
        ),
        ActivityStep(
          id: 'wg-task-0',
          name: '游园会任务1：每日WeGame登录 (+15硬币)',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: x6m5,
            iChartId: '643440',
            iSubChartId: '643440',
            sIdeToken: 'fo1scb',
          ),
        ),
        ActivityStep(
          id: 'wg-task-1',
          name: '游园会任务2：太初誓约 (+20硬币)',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: x6m5,
            iChartId: '643441',
            iSubChartId: '643441',
            sIdeToken: 'ABU7xa',
          ),
        ),
        ActivityStep(
          id: 'wg-task-2',
          name: '游园会任务3：推荐地下城 (+20硬币)',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: x6m5,
            iChartId: '643442',
            iSubChartId: '643442',
            sIdeToken: 'zSKvTx',
          ),
        ),
        ActivityStep(
          id: 'wg-task-3',
          name: '游园会任务4：末世录 (+30硬币)',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: x6m5,
            iChartId: '643443',
            iSubChartId: '643443',
            sIdeToken: 'zM8gF6',
          ),
        ),
        ActivityStep(
          id: 'wg-task-4',
          name: '游园会任务5：米歇尔 (+30硬币)',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: x6m5,
            iChartId: '643444',
            iSubChartId: '643444',
            sIdeToken: '1yEA5C',
          ),
        ),
        ActivityStep(
          id: 'wg-task-5',
          name: '游园会任务6：每日分享任务 (+10硬币)',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: x6m5,
            iChartId: '643445',
            iSubChartId: '643445',
            sIdeToken: 'ms7uXN',
          ),
        ),
        ActivityStep(
          id: 'wg-lottery',
          name: '嘉年华幸运抽奖',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: x6m5,
            iChartId: '643245',
            iSubChartId: '643245',
            sIdeToken: 'xzfnL9',
          ),
        ),
      ],
    ),
    ActivityConfig(
      id: 'live-dnf-celebration-2026',
      name: '2026 嘉年华官网活动 (1.6止)',
      description: '自动绑定默认角色，领取见面礼、每日活跃好礼、每日抽奖、浏览页面补签任务及累抽档位奖励。',
      category: '官网活动',
      url: 'https://dnf.qq.com/cp/celebration/index.html',
      enabled: true,
      expiresAt: '2027-01-06T18:00:00+08:00',
      createdAt: now,
      updatedAt: now,
      steps: const [
        ActivityStep(
          id: 'cel-auto-bind',
          name: '自动检查并绑定默认角色',
          kind: StepKind.ideBind,
          ideBind: IdeBindStepConfig(
            endpoint: x6m5,
            queryChartId: '646573',
            queryToken: '7v7jF5',
            commitChartId: '646574',
            commitToken: 'yuymec',
            referer: 'https://dnf.qq.com/cp/celebration/index.html',
          ),
        ),
        ActivityStep(
          id: 'cel-welcome',
          name: '领取见面礼包',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: x6m5,
            iChartId: '646566',
            iSubChartId: '646566',
            sIdeToken: 'y7Qoi2',
          ),
        ),
        ActivityStep(
          id: 'cel-day-gift',
          name: '领取每日活跃好礼',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: x6m5,
            iChartId: '646567',
            iSubChartId: '646567',
            sIdeToken: 'm6zysb',
          ),
        ),
        ActivityStep(
          id: 'cel-page-visit',
          name: '补签前置：记录浏览指定页面',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: x6m5,
            iChartId: '647482',
            iSubChartId: '647482',
            sIdeToken: 'SD2bll',
          ),
        ),
        ActivityStep(
          id: 'cel-recovery-2',
          name: '领取浏览网页补签奖励',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: x6m5,
            iChartId: '646570',
            iSubChartId: '646570',
            sIdeToken: 'TBj4Li',
            extraParams: {'sTaskKey': 'recovery2'},
          ),
        ),
        ActivityStep(
          id: 'cel-recovery-1',
          name: '领取浏览助手资讯补签奖励',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: x6m5,
            iChartId: '646569',
            iSubChartId: '646569',
            sIdeToken: 'spx38w',
            extraParams: {'sTaskKey': 'recovery1'},
          ),
        ),
        ActivityStep(
          id: 'cel-lottery',
          name: '每日活跃好礼抽奖',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: x6m5,
            iChartId: '646568',
            iSubChartId: '646568',
            sIdeToken: 'HPj5b6',
          ),
        ),
        ActivityStep(
          id: 'cel-lottery-2',
          name: '补签额外机会抽奖',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: x6m5,
            iChartId: '646568',
            iSubChartId: '646568',
            sIdeToken: 'HPj5b6',
          ),
        ),
        ActivityStep(
          id: 'cel-lty-1',
          name: '累积抽奖奖励（3次档位）',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: x6m5,
            iChartId: '646571',
            iSubChartId: '646571',
            sIdeToken: 'NIJm1l',
            extraParams: {'sLevelKey': '3'},
          ),
        ),
        ActivityStep(
          id: 'cel-lty-2',
          name: '累积抽奖奖励（6次档位）',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: x6m5,
            iChartId: '646571',
            iSubChartId: '646571',
            sIdeToken: 'NIJm1l',
            extraParams: {'sLevelKey': '6'},
          ),
        ),
      ],
    ),
    ActivityConfig(
      id: 'live-dnf-a20261126covers',
      name: '井盖杯挑战来袭 (12.27止)',
      description: '自动绑定默认角色，领取见面礼、每日任务 1~4 (+50经验) 与每周任务 1~4 (+100~200经验)。',
      category: '官网活动',
      url: 'https://dnf.qq.com/cp/a20261126covers/index.html',
      enabled: true,
      expiresAt: '2026-12-27',
      createdAt: now,
      updatedAt: now,
      steps: const [
        ActivityStep(
          id: 'cov-auto-bind',
          name: '自动检查并绑定默认角色',
          kind: StepKind.ideBind,
          ideBind: IdeBindStepConfig(
            endpoint: x6m5,
            queryChartId: '640164',
            queryToken: 'Y4oZxH',
            commitChartId: '640165',
            commitToken: 'TU99yr',
            referer: 'https://dnf.qq.com/cp/a20261126covers/index.html',
          ),
        ),
        ActivityStep(
          id: 'cov-welcome',
          name: '领取井盖杯见面礼',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: x6m5,
            iChartId: '641383',
            iSubChartId: '641383',
            sIdeToken: 'UszQuj',
            extraParams: {'rewardId': '1'},
          ),
        ),
        ActivityStep(
          id: 'cov-day1',
          name: '每日任务 1 (+50经验)',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: x6m5,
            iChartId: '641388',
            iSubChartId: '641388',
            sIdeToken: 'oSIie7',
          ),
        ),
        ActivityStep(
          id: 'cov-day2',
          name: '每日任务 2 (+50经验)',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: x6m5,
            iChartId: '641389',
            iSubChartId: '641389',
            sIdeToken: 'muEC8h',
          ),
        ),
        ActivityStep(
          id: 'cov-day3',
          name: '每日任务 3 (+50经验)',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: x6m5,
            iChartId: '641390',
            iSubChartId: '641390',
            sIdeToken: 'JSP07E',
          ),
        ),
        ActivityStep(
          id: 'cov-day4',
          name: '每日任务 4 (+50经验)',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: x6m5,
            iChartId: '641391',
            iSubChartId: '641391',
            sIdeToken: 'bGgcrb',
          ),
        ),
        ActivityStep(
          id: 'cov-week1',
          name: '每周任务 1 (+200经验)',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: x6m5,
            iChartId: '641400',
            iSubChartId: '641400',
            sIdeToken: 'Y2MZNu',
          ),
        ),
        ActivityStep(
          id: 'cov-week2',
          name: '每周任务 2 (+200经验)',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: x6m5,
            iChartId: '641404',
            iSubChartId: '641404',
            sIdeToken: 'zHKHyY',
          ),
        ),
        ActivityStep(
          id: 'cov-week3',
          name: '每周任务 3 (+100经验)',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: x6m5,
            iChartId: '641407',
            iSubChartId: '641407',
            sIdeToken: '7TaX5H',
          ),
        ),
        ActivityStep(
          id: 'cov-week4',
          name: '每周任务 4 (+100经验)',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: x6m5,
            iChartId: '641445',
            iSubChartId: '641445',
            sIdeToken: 'XzIh6l',
          ),
        ),
      ],
    ),
    ActivityConfig(
      id: 'live-dnf-a20260107guide',
      name: '千海天版本回流引导秘籍 (长期)',
      description: '自动绑定默认角色并领取千海天攻略礼包（装备提升礼盒、疲劳药、黑钻）。',
      category: '官网活动',
      url: 'https://dnf.qq.com/cp/a20260107guide/',
      enabled: true,
      createdAt: now,
      updatedAt: now,
      steps: const [
        ActivityStep(
          id: 'guide-auto-bind',
          name: '自动检查并绑定默认角色',
          kind: StepKind.ideBind,
          ideBind: IdeBindStepConfig(
            endpoint: x6m5,
            queryChartId: '553421',
            queryToken: 'Gp1Nn0',
            commitChartId: '553422',
            commitToken: 'mxBYKq',
            referer: 'https://dnf.qq.com/cp/a20260107guide/',
          ),
        ),
        ActivityStep(
          id: 'guide-visit',
          name: '前置：记录浏览千海天秘籍页面',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: x6m5,
            iChartId: '553425',
            iSubChartId: '553425',
            sIdeToken: 'rUoSmo',
          ),
        ),
        ActivityStep(
          id: 'guide-reward-1',
          name: '领取千海天秘籍引导礼包',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: x6m5,
            iChartId: '553424',
            iSubChartId: '553424',
            sIdeToken: 'PG1kEw',
          ),
        ),
      ],
    ),
    ActivityConfig(
      id: 'live-dnf-a20230817info',
      name: '绑定手机领好礼 · 666欢乐代币券 (长期)',
      description: '自动绑定默认角色并领取绑定手机好礼。',
      category: '官网活动',
      url: 'https://dnf.qq.com/cp/a20230817info/',
      enabled: true,
      createdAt: now,
      updatedAt: now,
      steps: const [
        ActivityStep(
          id: 'phone-auto-bind',
          name: '自动检查并绑定默认角色',
          kind: StepKind.ideBind,
          ideBind: IdeBindStepConfig(
            endpoint: commIde,
            queryChartId: '414379',
            queryToken: 'fpO2xS',
            commitChartId: '414380',
            commitToken: '332oXk',
            referer: 'https://dnf.qq.com/cp/a20230817info/',
          ),
        ),
        ActivityStep(
          id: 'phone-claim-1',
          name: '领取绑定手机 666 代币券好礼',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: commIde,
            iChartId: '415262',
            iSubChartId: '415262',
            sIdeToken: 'fkhpp0',
          ),
        ),
        ActivityStep(
          id: 'phone-claim-2',
          name: '领取绑定手机额外礼包',
          kind: StepKind.ide,
          ide: IdeStepConfig(
            endpoint: commIde,
            iChartId: '415395',
            iSubChartId: '415395',
            sIdeToken: 'kucrsq',
          ),
        ),
      ],
    ),
    ActivityConfig(
      id: 'live-dnf-gbot-30404',
      name: 'DNF 神迹冒险家专属见面礼 (12.29止)',
      description: 'gbot Ceiba 网关：自动领取见面礼与任务奖励。',
      category: '联动活动',
      url:
          'https://act.gbot.qq.com/gbot/act/a28ce67a73a8847e6ac715be7ae1b1a74/index.html',
      enabled: true,
      expiresAt: '2026-12-29',
      createdAt: now,
      updatedAt: now,
      steps: const [
        ActivityStep(
          id: 'gbot-506461',
          name: '领取神迹冒险家礼包 1',
          kind: StepKind.ceiba,
          ceiba: CeibaStepConfig(bizId: 'gbot', actId: '30404', flowId: '506461'),
        ),
        ActivityStep(
          id: 'gbot-506464',
          name: '领取神迹冒险家礼包 2',
          kind: StepKind.ceiba,
          ceiba: CeibaStepConfig(bizId: 'gbot', actId: '30404', flowId: '506464'),
        ),
        ActivityStep(
          id: 'gbot-506645',
          name: '领取神迹任务奖励 1',
          kind: StepKind.ceiba,
          ceiba: CeibaStepConfig(bizId: 'gbot', actId: '30404', flowId: '506645'),
        ),
        ActivityStep(
          id: 'gbot-506646',
          name: '领取神迹任务奖励 2',
          kind: StepKind.ceiba,
          ceiba: CeibaStepConfig(bizId: 'gbot', actId: '30404', flowId: '506646'),
        ),
      ],
    ),
    ActivityConfig(
      id: 'live-dnf-xinyue-15488',
      name: '心悦游戏特权专区 (长期)',
      description: '心悦 Ceiba 网关：尝试领取每日/每周/月度特权礼包与成就点。',
      category: '心悦',
      url: 'https://act.xinyue.qq.com/act/a20231103dnf/index.html',
      enabled: true,
      createdAt: now,
      updatedAt: now,
      steps: const [
        ActivityStep(
          id: 'xy-130233',
          name: '心悦特权每日礼包/成就点',
          kind: StepKind.ceiba,
          ceiba:
              CeibaStepConfig(bizId: 'tgclub', actId: '15488', flowId: '130233'),
        ),
        ActivityStep(
          id: 'xy-131049',
          name: '心悦周礼包 1',
          kind: StepKind.ceiba,
          ceiba:
              CeibaStepConfig(bizId: 'tgclub', actId: '15488', flowId: '131049'),
        ),
        ActivityStep(
          id: 'xy-131050',
          name: '心悦周礼包 2',
          kind: StepKind.ceiba,
          ceiba:
              CeibaStepConfig(bizId: 'tgclub', actId: '15488', flowId: '131050'),
        ),
        ActivityStep(
          id: 'xy-131051',
          name: '心悦月礼包',
          kind: StepKind.ceiba,
          ceiba:
              CeibaStepConfig(bizId: 'tgclub', actId: '15488', flowId: '131051'),
        ),
        ActivityStep(
          id: 'xy-131111',
          name: '心悦活跃额外奖励',
          kind: StepKind.ceiba,
          ceiba:
              CeibaStepConfig(bizId: 'tgclub', actId: '15488', flowId: '131111'),
        ),
      ],
    ),
    ActivityConfig(
      id: 'live-dnf-daoju-judou',
      name: 'DNF 道聚城每日聚豆签到 (长期)',
      description: '可选活动：老版道聚城接口需传统 QQ skey 登录态（默认关闭，不影响主通道领奖）。',
      category: '道聚城',
      url: 'https://daoju.qq.com/mall/judou.shtml?sBizCode=dnf',
      enabled: false,
      createdAt: now,
      updatedAt: now,
      steps: const [
        ActivityStep(
          id: 'djc-sign',
          name: '道聚城每日签到',
          kind: StepKind.ams,
          ams: AmsStepConfig(
            endpoint: 'https://comm.ams.game.qq.com/ams/ame/amesvr',
            sServiceType: 'djc',
            iActivityId: '11117',
            iFlowId: '96939',
            referer: 'https://daoju.qq.com/mall/judou.shtml?sBizCode=dnf',
          ),
        ),
        ActivityStep(
          id: 'djc-sign-status',
          name: '查询道聚城签到与聚豆奖励',
          kind: StepKind.ams,
          ams: AmsStepConfig(
            endpoint: 'https://comm.ams.game.qq.com/ams/ame/amesvr',
            sServiceType: 'djc',
            iActivityId: '11117',
            iFlowId: '153729',
            referer: 'https://daoju.qq.com/mall/judou.shtml?sBizCode=dnf',
          ),
        ),
      ],
    ),
    ActivityConfig(
      id: 'live-dnf-helper-chronicle',
      name: 'DNF 助手 · 编年有礼 4.0 (做任务 + 领奖励)',
      description:
          '全 HTTP 自动执行 4.0 协议：自动解析 uniqueRoleId → 上报行为任务 → 领个人/搭档经验 → 助手每日签到与月累签 → 一键领取全部等级奖励。',
      category: 'DNF助手',
      url: 'https://dzhu.qq.com/fe/dnf/calculation4.0/',
      enabled: true,
      createdAt: now,
      updatedAt: now,
      steps: const [
        ActivityStep(
          id: 'chronicle-full-run',
          name: '编年有礼 4.0 全自动（行为上报 + 领经验 + 签到 + 一键领等级奖励）',
          kind: StepKind.chronicle,
          chronicle: ChronicleStepConfig(
            reportBehaviors: true,
            claimTasks: true,
            claimSign: true,
            claimLevelRewards: true,
          ),
        ),
      ],
    ),
  ];
}
