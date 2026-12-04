import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;
import 'package:http/http.dart' as http;
import 'package:video_player/video_player.dart';

import 'app_extras.dart' show VideoPlayerPage;
import 'i18n.dart';

/// যেকোনো ফাইল (ভিডিও, ছবি, ডকুমেন্ট, ভয়েস) ডিভাইসে সেভ করা
Future<void> downloadMedia(BuildContext context, String url, String name) async {
  final messenger = ScaffoldMessenger.of(context);
  messenger.showSnackBar(SnackBar(content: m.Text(t('ডাউনলোড হচ্ছে...', 'Downloading...'))));
  try {
    final r = await http.get(Uri.parse(url));
    if (r.statusCode != 200) throw 'HTTP ${r.statusCode}';
    var n = name.trim().isEmpty ? 'file' : name.trim();
    if (!n.contains('.')) {
      final segs = Uri.parse(url).pathSegments;
      final last = segs.isNotEmpty ? segs.last : '';
      if (last.contains('.')) n = '$n.${last.split('.').last}';
    }
    final path = await FilePicker.platform.saveFile(fileName: n, bytes: r.bodyBytes);
    messenger.hideCurrentSnackBar();
    if (path != null) messenger.showSnackBar(SnackBar(content: m.Text(t('সেভ হয়েছে', 'Saved'))));
  } catch (e) {
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: m.Text(t('ডাউনলোড হয়নি: $e', 'Download failed: $e'))));
  }
}

/// চ্যাটের ভেতরেই বড় ভিডিও প্লেয়ার (প্লে/পজ, স্ক্রাবিং, ফুলস্ক্রিন, ডাউনলোড)
class InlineVideo extends StatefulWidget {
  final String url, title;
  const InlineVideo({super.key, required this.url, required this.title});
  @override
  State<InlineVideo> createState() => _InlineVideoState();
}

class _InlineVideoState extends State<InlineVideo> {
  late final VideoPlayerController _c;
  bool _ready = false, _err = false;

  @override
  void initState() {
    super.initState();
    _c = VideoPlayerController.networkUrl(Uri.parse(widget.url));
    _c.addListener(() {
      if (mounted) setState(() {});
    });
    _c.initialize().then((_) {
      if (mounted) setState(() => _ready = true);
    }).catchError((_) {
      if (mounted) setState(() => _err = true);
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _full() {
    _c.pause();
    Navigator.push(context, MaterialPageRoute(builder: (_) => VideoPlayerPage(url: widget.url, title: widget.title)));
  }

  @override
  Widget build(BuildContext context) {
    const w = 250.0;
    if (_err) {
      return InkWell(
        onTap: _full,
        child: SizedBox(
          width: w,
          height: 110,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.play_circle_fill, size: 40),
            const SizedBox(width: 8),
            Flexible(child: m.Text(widget.title, maxLines: 2, overflow: TextOverflow.ellipsis)),
            IconButton(icon: const Icon(Icons.download), onPressed: () => downloadMedia(context, widget.url, widget.title)),
          ]),
        ),
      );
    }
    if (!_ready) {
      return Container(
          width: w, height: 160, color: Colors.black, child: const Center(child: CircularProgressIndicator(strokeWidth: 2)));
    }
    final ar = _c.value.aspectRatio <= 0 ? 16 / 9 : _c.value.aspectRatio;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: w,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 340),
          child: AspectRatio(
            aspectRatio: ar,
            child: Stack(alignment: Alignment.center, children: [
              Positioned.fill(child: ColoredBox(color: Colors.black, child: VideoPlayer(_c))),
              GestureDetector(
                onTap: () => _c.value.isPlaying ? _c.pause() : _c.play(),
                child: AnimatedOpacity(
                  opacity: _c.value.isPlaying ? 0 : 1,
                  duration: const Duration(milliseconds: 200),
                  child: const CircleAvatar(
                      radius: 28, backgroundColor: Colors.black54, child: Icon(Icons.play_arrow, color: Colors.white, size: 36)),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  color: Colors.black45,
                  padding: const EdgeInsets.only(left: 6),
                  child: Row(children: [
                    Expanded(
                        child: VideoProgressIndicator(_c,
                            allowScrubbing: true, padding: const EdgeInsets.symmetric(vertical: 10))),
                    IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.fullscreen, color: Colors.white, size: 22),
                        onPressed: _full),
                    IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.download, color: Colors.white, size: 20),
                        onPressed: () => downloadMedia(context, widget.url, widget.title)),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
