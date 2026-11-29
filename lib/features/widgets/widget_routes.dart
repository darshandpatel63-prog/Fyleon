/// Session 25: which screen a home-screen widget / app shortcut asks for. Pure (unit tested).
/// The native side (MainActivity.fyleonRouteForAction) sends these names through `takeRoute`.
enum WidgetRoute { gpsCamera, video, gallery, music, recorder }

WidgetRoute? widgetRouteFromName(String? name) => switch (name) {
      'gps_camera' => WidgetRoute.gpsCamera,
      'video' => WidgetRoute.video,
      'gallery' => WidgetRoute.gallery,
      'music' => WidgetRoute.music,
      'recorder' => WidgetRoute.recorder,
      _ => null,
    };

/// The home-screen widgets Fyleon offers (name = native pin name).
class WidgetInfo {
  const WidgetInfo(this.name, this.title, this.subtitle, this.asset);

  final String name;
  final String title;
  final String subtitle;
  final String asset;
}

const fyleonWidgets = <WidgetInfo>[
  WidgetInfo('video', 'Videos', 'Opens your videos', 'assets/icon/widget_video.png'),
  WidgetInfo('gallery', 'Gallery', 'Opens your pictures', 'assets/icon/widget_gallery.png'),
  WidgetInfo('music', 'Music', 'Opens your music', 'assets/icon/widget_music.png'),
  WidgetInfo('recorder', 'Voice Recorder', 'Opens the recorder', 'assets/icon/widget_recorder.png'),
  WidgetInfo('gps_camera', 'GPS Camera', 'Opens the GPS camera', 'assets/icon/gps_camera.png'),
];
