import 'failures.dart';

/// Session only. Never retain raw exceptions, URLs, server text or stack
/// traces for the user-facing export. Only the displayed category is shared.
abstract final class FeedbackIssue {
  static String? _label;
  static DateTime? _time;
  static String? get recent {
    final time = _time;
    if (time == null ||
        DateTime.now().difference(time) > const Duration(minutes: 15)) {
      return null;
    }
    return _label;
  }

  static void note(Object error) {
    _time = DateTime.now();
    _label = switch (error) {
      NetworkFailure() => '网络连接失败',
      ServerFailure() => '服务端异常',
      ParseFailure() => '页面解析失败',
      AuthFailure() => '登录状态异常',
      RateLimitFailure() => '请求过于频繁',
      NotFoundFailure() => '内容不存在',
      ActionRejectedFailure() => '操作未成功',
      _ => '未知错误',
    };
  }
}
