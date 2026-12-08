String? resolvePickedDirectoryUri(Uri? uri) {
  if (uri == null) return null;
  if (uri.scheme == 'file') {
    return uri.toFilePath();
  }
  if (uri.scheme == 'content') {
    // Decode Android ExternalStorageProvider tree URIs (e.g. primary:Music or ABCD-1234:Videos)
    final decoded = Uri.decodeComponent(uri.toString());
    final treeIdx = decoded.indexOf('/tree/');
    if (treeIdx >= 0) {
      final treeSpec = decoded.substring(treeIdx + 6).split('/').first;
      final colonIdx = treeSpec.indexOf(':');
      if (colonIdx > 0) {
        final volume = treeSpec.substring(0, colonIdx);
        final relPath = treeSpec.substring(colonIdx + 1);
        final root = volume == 'primary'
            ? '/storage/emulated/0'
            : '/storage/$volume';
        return relPath.isEmpty ? root : '$root/$relPath';
      }
    }
  }
  return uri.path.isNotEmpty ? uri.path : null;
}
