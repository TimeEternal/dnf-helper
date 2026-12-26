import 'activity_models.dart';

const String kDnfQqConnectAppId = '101491592';
const String kDnfAmsTargetQqAppId = '1107991855';

class DnfHelperCredentials {
  const DnfHelperCredentials({
    required this.userId,
    required this.token,
    this.uniqueRoleId = '',
    this.cGameId = '10014',
    this.uin,
    this.openid,
    this.accessToken,
  });

  final String userId;
  final String token;
  final String uniqueRoleId;
  final String cGameId;
  final String? uin;
  final String? openid;
  final String? accessToken;

  bool get isValid => userId.trim().isNotEmpty && token.trim().isNotEmpty;

  DnfHelperCredentials copyWith({
    String? userId,
    String? token,
    String? uniqueRoleId,
    String? cGameId,
    String? uin,
    String? openid,
    String? accessToken,
  }) {
    return DnfHelperCredentials(
      userId: userId ?? this.userId,
      token: token ?? this.token,
      uniqueRoleId: uniqueRoleId ?? this.uniqueRoleId,
      cGameId: cGameId ?? this.cGameId,
      uin: uin ?? this.uin,
      openid: openid ?? this.openid,
      accessToken: accessToken ?? this.accessToken,
    );
  }

  Map<String, dynamic> toJson() => {
    'userId': userId,
    'token': token,
    'uniqueRoleId': uniqueRoleId,
    'cGameId': cGameId,
    if (uin != null && uin!.isNotEmpty) 'uin': uin,
    if (openid != null && openid!.isNotEmpty) 'openid': openid,
    if (accessToken != null && accessToken!.isNotEmpty)
      'accessToken': accessToken,
  };

  factory DnfHelperCredentials.fromJson(Map<String, dynamic> json) {
    return DnfHelperCredentials(
      userId: (json['userId'] ?? '').toString(),
      token: (json['token'] ?? '').toString(),
      uniqueRoleId: (json['uniqueRoleId'] ?? '').toString(),
      cGameId: (json['cGameId'] ?? '10014').toString(),
      uin: json['uin']?.toString(),
      openid: json['openid']?.toString(),
      accessToken: json['accessToken']?.toString(),
    );
  }
}

class AccountProfile {
  const AccountProfile({
    this.id = 'default',
    this.label = '默认 QQ 账号',
    this.partition = 'persist:dnf-account-default',
    this.uin,
    this.nickname,
    this.avatarUrl,
    this.areaId = '',
    this.areaName = '',
    this.roleId = '',
    this.roleName = '',
    this.lastLoginAt,
    this.helperAuth,
    this.helperIdentity,
    this.exchangePriorities = const {},
  });

  final String id;
  final String label;
  final String partition;
  final String? uin;
  final String? nickname;
  final String? avatarUrl;
  final String areaId;
  final String areaName;
  final String roleId;
  final String roleName;
  final String? lastLoginAt;
  final DnfHelperCredentials? helperAuth;
  final String? helperIdentity;
  final Map<String, List<ExchangePriorityPref>> exchangePriorities;

  String get displayName {
    if (nickname?.trim().isNotEmpty == true) return nickname!;
    final qq = uin ?? helperAuth?.uin;
    if (qq?.isNotEmpty == true && !qq!.startsWith('QC:')) return 'QQ $qq';
    return label;
  }

  String get roleDescription =>
      [areaName, roleName].where((part) => part.isNotEmpty).join(' · ');

  static const _unset = Object();

  AccountProfile copyWith({
    String? id,
    String? label,
    String? partition,
    Object? uin = _unset,
    Object? nickname = _unset,
    Object? avatarUrl = _unset,
    String? areaId,
    String? areaName,
    String? roleId,
    String? roleName,
    Object? lastLoginAt = _unset,
    Object? helperAuth = _unset,
    Object? helperIdentity = _unset,
    Map<String, List<ExchangePriorityPref>>? exchangePriorities,
  }) {
    return AccountProfile(
      id: id ?? this.id,
      label: label ?? this.label,
      partition: partition ?? this.partition,
      uin: identical(uin, _unset) ? this.uin : uin as String?,
      nickname: identical(nickname, _unset)
          ? this.nickname
          : nickname as String?,
      avatarUrl: identical(avatarUrl, _unset)
          ? this.avatarUrl
          : avatarUrl as String?,
      areaId: areaId ?? this.areaId,
      areaName: areaName ?? this.areaName,
      roleId: roleId ?? this.roleId,
      roleName: roleName ?? this.roleName,
      lastLoginAt: identical(lastLoginAt, _unset)
          ? this.lastLoginAt
          : lastLoginAt as String?,
      helperAuth: identical(helperAuth, _unset)
          ? this.helperAuth
          : helperAuth as DnfHelperCredentials?,
      helperIdentity: identical(helperIdentity, _unset)
          ? this.helperIdentity
          : helperIdentity as String?,
      exchangePriorities: exchangePriorities ?? this.exchangePriorities,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'partition': partition,
    'uin': uin,
    'nickname': nickname,
    'avatarUrl': avatarUrl,
    'areaId': areaId,
    'areaName': areaName,
    'roleId': roleId,
    'roleName': roleName,
    'lastLoginAt': lastLoginAt,
    if (helperAuth != null) 'helperAuth': helperAuth!.toJson(),
    if (helperIdentity != null) 'helperIdentity': helperIdentity,
    if (exchangePriorities.isNotEmpty)
      'exchangePriorities': {
        for (final entry in exchangePriorities.entries)
          entry.key: entry.value.map((e) => e.toJson()).toList(),
      },
  };

  factory AccountProfile.fromJson(Map<String, dynamic> json) {
    final helperJson = json['helperAuth'];
    final rawPriorities = json['exchangePriorities'];
    final priorities = <String, List<ExchangePriorityPref>>{};
    if (rawPriorities is Map) {
      for (final entry in rawPriorities.entries) {
        final list = entry.value;
        if (list is List) {
          final parsed = list
              .whereType<Map<String, dynamic>>()
              .map(ExchangePriorityPref.fromJson)
              .where((e) => e.key.isNotEmpty)
              .toList();
          if (parsed.isNotEmpty) {
            priorities[entry.key.toString()] = parsed;
          }
        }
      }
    }
    return AccountProfile(
      id: (json['id'] ?? 'default').toString(),
      label: (json['label'] ?? '默认 QQ 账号').toString(),
      partition: (json['partition'] ?? 'persist:dnf-account-default')
          .toString(),
      uin: json['uin']?.toString(),
      nickname: json['nickname']?.toString(),
      avatarUrl: json['avatarUrl']?.toString(),
      areaId: (json['areaId'] ?? '').toString(),
      areaName: (json['areaName'] ?? '').toString(),
      roleId: (json['roleId'] ?? '').toString(),
      roleName: (json['roleName'] ?? '').toString(),
      lastLoginAt: json['lastLoginAt']?.toString(),
      helperAuth: helperJson is Map<String, dynamic>
          ? DnfHelperCredentials.fromJson(helperJson)
          : null,
      helperIdentity: json['helperIdentity']?.toString(),
      exchangePriorities: priorities,
    );
  }
}

class AuthDomainStatus {
  const AuthDomainStatus({
    required this.domain,
    required this.hasUin,
    required this.hasSkey,
    required this.hasPSkey,
    required this.gtk,
  });

  final String domain;
  final bool hasUin;
  final bool hasSkey;
  final bool hasPSkey;
  final int? gtk;
}

enum ChannelAuthState { none, valid, expired, unknown }

class AuthSnapshot {
  const AuthSnapshot({
    required this.loggedIn,
    required this.account,
    required this.cookieCount,
    required this.domains,
    required this.checkedAt,
    required this.message,
    ChannelAuthState? webState,
    ChannelAuthState? helperState,
    this.webMessage = '',
    this.helperMessage = '',
  }) : webState =
           webState ??
           (loggedIn ? ChannelAuthState.valid : ChannelAuthState.none),
       helperState = helperState ?? ChannelAuthState.none;

  final bool loggedIn;
  final AccountProfile account;
  final int cookieCount;
  final List<AuthDomainStatus> domains;
  final String checkedAt;
  final String message;
  final ChannelAuthState webState;
  final ChannelAuthState helperState;
  final String webMessage;
  final String helperMessage;

  bool get hasStoredHelperCreds => account.helperAuth?.isValid ?? false;
  bool get hasHelperAuth => helperState == ChannelAuthState.valid;
  bool get isWebExpired => webState == ChannelAuthState.expired;
  bool get isHelperExpired => helperState == ChannelAuthState.expired;
  bool get hasAnyExpired => isWebExpired || isHelperExpired;

  AuthSnapshot withAccount(AccountProfile profile, {int? cookieCount}) =>
      AuthSnapshot(
        loggedIn: loggedIn,
        account: profile,
        cookieCount: cookieCount ?? this.cookieCount,
        domains: domains,
        checkedAt: checkedAt,
        message: message,
        webState: webState,
        helperState: helperState,
        webMessage: webMessage,
        helperMessage: helperMessage,
      );
}

class QcAuthCredentials {
  const QcAuthCredentials({
    required this.acctype,
    required this.openid,
    required this.accessToken,
    required this.appid,
  });

  final String acctype;
  final String openid;
  final String accessToken;
  final String appid;
}

class DnfServerItem {
  const DnfServerItem({
    required this.id,
    required this.name,
    this.status = '1',
  });

  final String id;
  final String name;
  final String status;
}

class DnfRegionGroup {
  const DnfRegionGroup({
    required this.id,
    required this.name,
    required this.servers,
  });

  final String id;
  final String name;
  final List<DnfServerItem> servers;
}

class DnfRoleInfo {
  const DnfRoleInfo({
    required this.roleId,
    required this.roleName,
    this.roleJob = '',
    this.roleLevel = '',
  });

  final String roleId;
  final String roleName;
  final String roleJob;
  final String roleLevel;
}

class DnfRolesQueryResult {
  const DnfRolesQueryResult({
    required this.ok,
    required this.areaId,
    required this.roles,
    required this.message,
    this.retCode,
    this.rawPreview,
    this.checkparam,
    this.md5str,
  });

  final bool ok;
  final String areaId;
  final List<DnfRoleInfo> roles;
  final String message;
  final String? retCode;
  final String? rawPreview;
  final String? checkparam;
  final String? md5str;
}

class DnfDiscoveredAreaRoles {
  const DnfDiscoveredAreaRoles({
    required this.regionId,
    required this.regionName,
    required this.areaId,
    required this.areaName,
    required this.roles,
  });

  final String regionId;
  final String regionName;
  final String areaId;
  final String areaName;
  final List<DnfRoleInfo> roles;
}

class DnfRoleScanResult {
  const DnfRoleScanResult({
    required this.ok,
    required this.scannedCount,
    required this.found,
    required this.message,
  });

  final bool ok;
  final int scannedCount;
  final List<DnfDiscoveredAreaRoles> found;
  final String message;
}
