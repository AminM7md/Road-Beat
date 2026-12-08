class StorageKeys {
  StorageKeys._();

  // Shell / Navigation state
  static const String lastView = 'road_beat_last_view';

  // Music persistence
  static const String lastTrackId = 'road_beat_last_track_id';
  static const String lastPlaybackType = 'road_beat_last_playback_type';
  static const String resumePlaybackOnStartup =
      'road_beat_resume_playback_on_startup';
  static const String lastMusicFolderId = 'road_beat_last_music_folder_id';
  static const String lastAudioPositionSec =
      'road_beat_last_audio_position_sec';
  static const String audioShuffle = 'road_beat_audio_shuffle';
  static const String audioRepeatMode = 'road_beat_audio_repeat_mode';
  static const String audioSourceBreadcrumb = 'road_beat_audio_breadcrumb';
  static const String customTracksJson = 'road_beat_custom_tracks_json';

  // Video persistence
  static const String lastVideoId = 'road_beat_last_video_id';
  static const String lastVideoFolderId = 'road_beat_last_video_folder_id';
  static const String lastVideoPositionSec =
      'road_beat_last_video_position_sec';
  static const String videoShuffle = 'road_beat_video_shuffle';
  static const String videoRepeatMode = 'road_beat_video_repeat_mode';
  static const String customVideosJson = 'road_beat_custom_videos_json';

  // Persistent USB + On-Device media catalog cache (survives screen off & reboots)
  static const String cachedAudioCatalogJson =
      'road_beat_cached_audio_catalog_v2';
  static const String cachedVideoCatalogJson =
      'road_beat_cached_video_catalog_v2';
}
