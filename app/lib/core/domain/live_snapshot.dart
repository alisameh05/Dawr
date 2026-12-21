/// Repository value and freshness metadata kept outside the API wire models.
final class LiveSnapshot<T> {
  const LiveSnapshot(
    this.data, {
    required this.isFromCache,
    required this.serverAttempted,
  });

  const LiveSnapshot.server(T data)
    : this(data, isFromCache: false, serverAttempted: true);

  final T data;
  final bool isFromCache;

  /// Set once the initial server check has succeeded or failed. An initial
  /// cache hit alone does not establish an outage.
  final bool serverAttempted;
}
