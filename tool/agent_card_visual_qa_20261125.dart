import 'package:flutter/material.dart';
import 'package:cookieweb_app/pages/agent_portal/agent_create_card_page.dart';
void main() => runApp(MaterialApp(debugShowCheckedModeBanner: false, theme: ThemeData(useMaterial3: true, colorSchemeSeed: const Color(0xff008cff), scaffoldBackgroundColor: Colors.white, appBarTheme: const AppBarTheme(backgroundColor: Colors.white, surfaceTintColor: Colors.transparent)), home: const AgentCreateCardPage(appName: '我在来测试')));
