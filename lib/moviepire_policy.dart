/// Matches Android's MoviepirePolicy: only known provider pages and assets may load.
enum MoviepireRequest { page, resource, token, media, blocked }

/// HttpClient may decode gzip; WebView2 must receive headers describing the bytes we actually return.
List<Map<String, String>> moviepireResponseHeaders(Map<String, List<String>> headers, {required bool decompressed}) => [
  for (final entry in headers.entries)
    if (entry.key.toLowerCase() != 'content-length' && entry.key.toLowerCase() != 'transfer-encoding' &&
        !(decompressed && entry.key.toLowerCase() == 'content-encoding'))
      for (final value in entry.value) {'name': entry.key, 'value': value},
];

MoviepireRequest moviepireRequest(String url, {required bool document, bool mainFrame = false}) {
  final u = Uri.tryParse(url);
  if (u == null || u.scheme != 'https' || u.host.isEmpty || u.userInfo.isNotEmpty ||
      u.hasFragment || (u.hasPort && u.port != 443)) {
    return MoviepireRequest.blocked;
  }
  const pages = {'screenfetch4.cyou', 'stellarconductornexus.com'};
  if (document) {
    return pages.contains(u.host) || (!mainFrame && u.host == 'challenges.cloudflare.com')
        ? MoviepireRequest.page : MoviepireRequest.blocked;
  }
  if (u.path == '/generate.php') return MoviepireRequest.token;
  if (u.path.startsWith('/pl/') && u.path.endsWith('/master.m3u8')) return MoviepireRequest.media;
  return {...pages, 'data.vidsrc.sh', 'cdn.jsdelivr.net', 'challenges.cloudflare.com',
    'fonts.googleapis.com', 'fonts.gstatic.com', 'image.tmdb.org', 'www.gstatic.com'}.contains(u.host)
      ? MoviepireRequest.resource : MoviepireRequest.blocked;
}
