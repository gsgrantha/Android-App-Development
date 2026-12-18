import 'package:chatbook/chat_page.dart';
import 'package:chatbook/topics_page.dart';
import 'package:flutter/material.dart';

/// Group khulbe: topics on thakle Topics page, na hole sorasori chat.
void openGroupChat(BuildContext context, String groupId, {bool topicsEnabled = false}) {
  Navigator.push(context, MaterialPageRoute(builder: (context) {
    return topicsEnabled ? TopicsPage(groupId: groupId) : ChatPage(groupId: groupId);
  }));
}
