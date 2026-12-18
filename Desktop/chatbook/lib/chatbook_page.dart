import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

class ChatBookPage extends StatefulWidget {
  const ChatBookPage({super.key});

  @override
  State<ChatBookPage> createState() => _ChatBookPageState();
}

class _ChatBookPageState extends State<ChatBookPage> {
  final FirebaseAuth auth = FirebaseAuth.instance;
  final FirebaseFirestore firestore = FirebaseFirestore.instance;
  final FirebaseStorage storage = FirebaseStorage.instance;
  final TextEditingController messageController = TextEditingController();

  @override
  void dispose() {
    messageController.dispose();
    super.dispose();
  }

  Future<void> saveMessage(String url) async {
    await firestore.collection("pondit_messages").add({
      "sender": auth.currentUser?.email ?? "unknown",
      "text": messageController.text,
      "timestamp": DateTime.now().microsecondsSinceEpoch,
      "imageUrl": url,
    });
  }

  Future<void> sendTextMessage() async {
    if (messageController.text.trim().isEmpty) return;
    try {
      await saveMessage("no-image");
      messageController.clear();
    } catch (error) {
      _showError(error);
    }
  }

  Future<void> getImageFromCameraOrGallery(ImageSource source) async {
    try {
      final ImagePicker picker = ImagePicker();
      final XFile? file = await picker.pickImage(source: source);
      if (file == null) return;

      final String fileName =
          'pondit_${DateTime.now().microsecondsSinceEpoch}.png';
      final Reference ref =
          storage.ref().child("pondit_photo").child(fileName);

      await ref.putFile(File(file.path));
      final String url = await ref.getDownloadURL();
      await saveMessage(url);
      messageController.clear();
    } catch (error) {
      _showError(error);
    }
  }

  void _showError(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(error.toString())),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: null,
        actions: [
          IconButton(
            onPressed: () {},
            icon: const Icon(Icons.close),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MessageStream(firestore: firestore),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  width: 32,
                  child: IconButton(
                    onPressed: () async {
                      await getImageFromCameraOrGallery(ImageSource.gallery);
                    },
                    icon: const Icon(Icons.image, size: 20, color: Colors.blue),
                  ),
                ),
                SizedBox(
                  width: 32,
                  child: IconButton(
                    onPressed: () async {
                      await getImageFromCameraOrGallery(ImageSource.camera);
                    },
                    icon: const Icon(Icons.camera_alt,
                        size: 20, color: Colors.blue),
                  ),
                ),
                Expanded(
                  child: TextField(
                    controller: messageController,
                    decoration: const InputDecoration(
                      contentPadding:
                          EdgeInsets.symmetric(vertical: 10, horizontal: 20),
                      filled: true,
                      fillColor: Colors.black54,
                      hintText: "Type your message here",
                      hintStyle: TextStyle(
                          fontWeight: FontWeight.normal, color: Colors.grey),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: sendTextMessage,
                  child: const Text("Send"),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class MessageStream extends StatelessWidget {
  final FirebaseFirestore firestore;

  const MessageStream({required this.firestore, super.key});

  @override
  Widget build(BuildContext context) {
    final String? myEmail = FirebaseAuth.instance.currentUser?.email;

    return StreamBuilder<QuerySnapshot>(
      stream: firestore
          .collection("pondit_messages")
          .orderBy("timestamp", descending: true)
          .snapshots(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return Container();
        }

        final List<MessageBubble> messageWidgetList = [];

        for (final QueryDocumentSnapshot querySnapshot in snapshot.data!.docs) {
          final String mMessage = querySnapshot.get("text");
          final String mSender = querySnapshot.get("sender");
          final String mImageUrl = querySnapshot.get("imageUrl");

          messageWidgetList.add(
            MessageBubble(
              isUserMe: mSender == myEmail,
              msgSender: mSender,
              msgText: mMessage,
              imageUrl: mImageUrl,
            ),
          );
        }

        return Expanded(
          child: ListView(
            reverse: true,
            children: messageWidgetList,
          ),
        );
      },
    );
  }
}

class MessageBubble extends StatelessWidget {
  final String? msgText;
  final String? msgSender;
  final bool? isUserMe;
  final String? imageUrl;

  const MessageBubble({
    this.imageUrl,
    this.isUserMe,
    this.msgSender,
    this.msgText,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final bool me = isUserMe == true;

    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment:
            me ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Text(
            msgSender ?? "",
            style: const TextStyle(fontSize: 12, color: Colors.white),
          ),
          imageUrl == 'no-image'
              ? Material(
                  color: me ? Colors.blue : Colors.white,
                  borderRadius: BorderRadius.only(
                    bottomLeft: const Radius.circular(50),
                    bottomRight: const Radius.circular(50),
                    topLeft: me
                        ? const Radius.circular(50)
                        : const Radius.circular(0),
                    topRight: me
                        ? const Radius.circular(0)
                        : const Radius.circular(50),
                  ),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(vertical: 10, horizontal: 20),
                    child: Text(
                      msgText ?? "",
                      style: TextStyle(
                        fontSize: 15,
                        color: me ? Colors.white : Colors.blue,
                      ),
                    ),
                  ),
                )
              : Container(
                  height: 200,
                  width: 200,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.grey[200],
                    borderRadius: BorderRadius.circular(16),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Image.network(
                    imageUrl!,
                    width: 200,
                    height: 200,
                    fit: BoxFit.cover,
                    alignment: Alignment.center,
                  ),
                ),
        ],
      ),
    );
  }
}
