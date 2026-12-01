/// Invite links: `https://host/join/ROOMID-1234` (opens the app on Android)
/// or the older `https://host/#join=ROOMID-1234`.
String? joinCodeOf(Uri link) {
  final path = link.pathSegments;
  if (path.length == 2 && path[0] == 'join' && path[1].contains('-')) {
    return path[1];
  }
  if (link.fragment.startsWith('join=')) return link.fragment.substring(5);
  return null;
}

/// "ROOMID-1234" from a link that opens the spectator screen on a TV:
/// `https://host/watch/ROOMID-1234`.
String? watchCodeOf(Uri link) {
  final path = link.pathSegments;
  if (path.length == 2 && path[0] == 'watch' && path[1].contains('-')) {
    return path[1];
  }
  return null;
}
