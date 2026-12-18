import 'package:chatbook/utils.dart';
import 'package:chatbook/widgets.dart';
import 'package:flutter/material.dart';

/// Ekta chat-e pathano shob photo grid-e.
class MediaGalleryPage extends StatelessWidget {
  final List<String> images;

  const MediaGalleryPage({required this.images, super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Shared media')),
      body: images.isEmpty
          ? Center(
              child: Text(
                'No photos shared yet',
                style: TextStyle(color: subtleColor(context)),
              ),
            )
          : GridView.builder(
              padding: const EdgeInsets.all(8),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 6,
                crossAxisSpacing: 6,
              ),
              itemCount: images.length,
              itemBuilder: (context, index) {
                return GestureDetector(
                  onTap: () {
                    Navigator.push(context, MaterialPageRoute(builder: (context) {
                      return ImageViewerPage(base64Data: images[index]);
                    }));
                  },
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Base64Image(data: images[index], fit: BoxFit.cover),
                  ),
                );
              },
            ),
    );
  }
}
