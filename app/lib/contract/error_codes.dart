// 认证相关错误码：数值必须与 contracts/error-codes.json 一致。
// 生成物只覆盖 ui/src/gen；Dart 侧在 check-flutter 落地前先手抄，改动契约时要同步这里。
class AuthErrorCode {
  const AuthErrorCode._();

  static const int unauthenticated = 1001;
  static const int badCredentials = 1002;
  static const int totpRequired = 1003;
  static const int totpInvalid = 1004;
  static const int inviteInvalid = 1005;
  static const int forbidden = 1006;
  static const int locked = 1007;
  static const int deviceRevoked = 1008;
}

/// 文件/存储相关错误码。
class FileErrorCode {
  const FileErrorCode._();

  static const int missingParam = 2001;
  static const int invalidParam = 2002;
  static const int notFound = 2003;
  static const int versionConflict = 2004;
  static const int idempotencyConflict = 2005;
  static const int quotaExceeded = 2006;
  static const int unsupportedMedia = 2007;
  static const int folderNotEmpty = 2008;
}

/// 网络/传输相关错误码。
class NetworkErrorCode {
  const NetworkErrorCode._();

  static const int serverUnreachable = 3001;
  static const int tlsUntrusted = 3002;
  static const int contractMismatch = 3003;
  static const int cursorExpired = 3004;
  static const int uploadInterrupted = 3005;
  static const int chunkShaMismatch = 3006;
}

/// 业务/资源相关错误码。
class BusinessErrorCode {
  const BusinessErrorCode._();

  static const int alreadyDeleted = 4001;
  static const int scheduleConflict = 4002;
  static const int occurrenceExpired = 4003;
  static const int feedUnreachable = 4004;
  static const int lunarOutOfRange = 4005;
}

/// 服务端错误码。
class ServerErrorCode {
  const ServerErrorCode._();

  static const int dbError = 5001;
  static const int storageWriteFailed = 5002;
  static const int pushFailed = 5003;
  static const int backupFailed = 5004;
  static const int feedParseFailed = 5005;
  static const int configMissing = 5006;
}

/// 平台/功能相关错误码。
class PlatformErrorCode {
  const PlatformErrorCode._();

  static const int platformUnsupported = 6001;
  static const int publicSignupDisabled = 6002;
  static const int externalShareDisabled = 6003;
  static const int featureNotEnabled = 6004;
  static const int webviewTooOld = 6005;
}

/// 用户取消。
class UserErrorCode {
  const UserErrorCode._();

  static const int userCancelled = 1300;
}

/// 所有错误码 → 用户可见文案的映射（手册 3.2）。
const Map<int, String> allErrorMessages = <int, String>{
  AuthErrorCode.unauthenticated: '未认证或会话失效',
  AuthErrorCode.badCredentials: '密码错误，检查后重试',
  AuthErrorCode.totpRequired: '需要二次验证',
  AuthErrorCode.totpInvalid: '验证码错误，重新输入',
  AuthErrorCode.inviteInvalid: '邀请码无效或已过期',
  AuthErrorCode.forbidden: '权限不足，联系管理员',
  AuthErrorCode.locked: '失败次数过多被锁，15 分钟后重试',
  AuthErrorCode.deviceRevoked: '设备已撤销，重新绑定设备',
  FileErrorCode.missingParam: '参数缺失，检查请求',
  FileErrorCode.invalidParam: '参数格式错，检查请求',
  FileErrorCode.notFound: '资源不存在',
  FileErrorCode.versionConflict: '版本冲突，刷新后重试',
  FileErrorCode.idempotencyConflict: '同 opId 内容不同，不要复用',
  FileErrorCode.quotaExceeded: '超出配额，清理文件或联系管理员',
  FileErrorCode.unsupportedMedia: '媒体类型不支持，换格式',
  FileErrorCode.folderNotEmpty: '文件夹非空，先清空',
  NetworkErrorCode.serverUnreachable: '服务端不可达（检查网络/隧道）',
  NetworkErrorCode.tlsUntrusted: '证书不受信，重装证书或 APK',
  NetworkErrorCode.contractMismatch: '契约版本不兼容，升级客户端或服务端',
  NetworkErrorCode.cursorExpired: '同步游标过期，全量重同步',
  NetworkErrorCode.uploadInterrupted: '上传中断，续传',
  NetworkErrorCode.chunkShaMismatch: '分片校验失败，重传该片',
  BusinessErrorCode.alreadyDeleted: '资源在回收站，从回收站恢复',
  BusinessErrorCode.scheduleConflict: '日程冲突，改时间',
  BusinessErrorCode.occurrenceExpired: '提醒已过窗口，忽略',
  BusinessErrorCode.feedUnreachable: '新闻源不可达，管理员检查源',
  BusinessErrorCode.lunarOutOfRange: '农历超出 1900–2100，改用公历',
  ServerErrorCode.dbError: '数据库错误，看 doctor 日志',
  ServerErrorCode.storageWriteFailed: '存储写入失败，检查磁盘空间',
  ServerErrorCode.pushFailed: '通知投递失败，重连后自动补',
  ServerErrorCode.backupFailed: '备份失败，看报告 degraded',
  ServerErrorCode.feedParseFailed: '源解析失败，管理员换源',
  ServerErrorCode.configMissing: '配置缺失，运行 doctor',
  PlatformErrorCode.platformUnsupported: '明确不做 iOS/Web，使用 Android 客户端',
  PlatformErrorCode.publicSignupDisabled: '禁止开放注册，使用邀请码',
  PlatformErrorCode.externalShareDisabled: '禁止外部分享，仅家庭内部使用',
  PlatformErrorCode.featureNotEnabled: '可选功能未启用，看延后清单',
  PlatformErrorCode.webviewTooOld: '系统 WebView 内核过旧，更新 Android System WebView',
  UserErrorCode.userCancelled: '用户取消',
};
