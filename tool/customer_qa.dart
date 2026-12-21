import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:cookieweb_app/core/storage/storage.dart';
import 'package:cookieweb_app/core/network/api_client.dart';
import 'package:cookieweb_app/pages/login/register_page.dart';
import 'package:cookieweb_app/pages/single/single_card_detail_page.dart';
bool email = false;
class Fixture implements HttpClientAdapter {
 @override Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? s, Future<void>? c) async {
 dynamic data = {};
 if(o.path.contains('login-mode')) data={'registerOpen':1,'emailVaild':email,'registerValid':email?'email':'pic'};
 if(o.path.endsWith('/captcha')) data={'auth':'fixture-auth','img':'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'};
 if(o.path.contains('/single/info/')) data={'card':{'id':1,'appId':1,'card':'QA-ONLY'},'config':{'bindMac':0,'bindIp':0,'unbind':0,'unbindTime':0,'unbindCount':0,'unbindMac':0,'macMore':1,'macMoreCount':2,'macOnlineRule':0,'heartTime':30,'heartCount':5,'heartExtentTime':5}};
 return ResponseBody.fromString(jsonEncode({'code':1,'data':data}),200,headers:{'content-type':['application/json']});
 }
 @override void close({bool force=false}){}
}
Future<void> main() async {
 WidgetsFlutterBinding.ensureInitialized(); await Storage.init();
 ApiClient.instance.testingTransport.httpClientAdapter=Fixture();
 runApp(MaterialApp(home:Builder(builder:(context)=>Scaffold(appBar:AppBar(title:const Text('隔离验收')),body:Column(children:[
 for(final enabled in [false,true]) ElevatedButton(onPressed:(){email=enabled;Navigator.push(context,MaterialPageRoute(builder:(_)=>const RegisterPage()));},child:Text(enabled?'邮箱开启':'邮箱关闭')),
 ElevatedButton(onPressed:()=>Navigator.push(context,MaterialPageRoute(settings:const RouteSettings(arguments:{'cardId':'1','appId':'1'}),builder:(_)=>const SingleCardDetailPage())),child:const Text('单卡编辑')),
 ])))));
}
