import 'package:cookieweb_app/pages/agent_portal/agent_home_page.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:cookieweb_app/core/storage/storage.dart';
import 'package:cookieweb_app/core/network/api_client.dart';
import 'package:cookieweb_app/pages/agent_portal/agent_single_page.dart';
import 'package:cookieweb_app/pages/agent_portal/agent_message_page.dart';
import 'package:cookieweb_app/services/remote_update_service.dart';
class Fixture implements HttpClientAdapter {
 @override Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? s, Future<void>? c) async {
 dynamic data={};
 if(o.path.contains('/agent/app/')) data=[{'appId':1,'appName':'验收应用'}];
 if(o.path.contains('/single/price/')) data={'moneyQuarter':1};
 if(o.path.contains('/single/single')) data={'total':1,'data':[{'id':1,'card':'98924419031621571327164622139243','type':5,'createId':42,'fromTime':'2026-11-15 10:00:00','endTime':'2027-02-15 10:00:00','createTime':'2026-11-15 09:00:00','mark':'隔离验收','mac':'QA-DEVICE','ip':'192.0.2.1'}]};
 if(o.path.contains('/message/')) data={'total':1,'data':[{'id':1,'title':'验收站内信','content':'正文内容','senderAdminName':'不应显示的发信人','messageCreateTime':'2026-11-15 10:00:00','readStatus':1}]};
 if(o.path.endsWith('/message/details')) data={'content':'正文内容','senderAdminName':'不应显示的发信人'};
 return ResponseBody.fromString(jsonEncode({'code':1,'data':data}),200,headers:{'content-type':['application/json']});
 }
 @override void close({bool force=false}){}
}
Future<void> main() async {
 WidgetsFlutterBinding.ensureInitialized();await Storage.init();await RemoteUpdateService.loadInstalledVersion();
 ApiClient.instance.testingTransport.httpClientAdapter=Fixture();
 runApp(MaterialApp(routes:{'/agentMessage':(_)=>const AgentMessagePage()},home:Builder(builder:(context)=>Scaffold(appBar:AppBar(title:Text('验收版本 ${RemoteUpdateService.localVersion}')),body:Column(children:[
 ElevatedButton(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const AgentSinglePage())),child:const Text('代理卡密')),
 ElevatedButton(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const AgentMessagePage())),child:const Text('代理消息')),
 ElevatedButton(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const AgentHomePage())),child:const Text('代理首页')),
 ])))));
}
