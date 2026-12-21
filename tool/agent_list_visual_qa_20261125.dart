import 'package:flutter/material.dart';
import 'package:cookieweb_app/pages/agent_portal/agent_single_page.dart';
import 'package:cookieweb_app/core/storage/storage.dart';
import 'package:cookieweb_app/core/network/api_client.dart';
import 'agent_qa.dart' show Fixture;
Future<void> main() async {
 WidgetsFlutterBinding.ensureInitialized(); await Storage.init();
 ApiClient.instance.testingTransport.httpClientAdapter=Fixture();
 runApp(const MaterialApp(debugShowCheckedModeBanner:false,home:AgentSinglePage()));
}

