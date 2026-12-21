import 'dart:convert';
import 'package:flutter/material.dart';
import '../../core/network/api.dart';
import '../../core/network/api_client.dart';

class ShopGoodsPage extends StatefulWidget {
  const ShopGoodsPage({super.key});
  @override
  State<ShopGoodsPage> createState() => _ShopGoodsPageState();
}

class _ShopGoodsPageState extends State<ShopGoodsPage> {
  String _appId = '';
  bool _initialized = false, _loading = true, _saving = false;
  int _status = 1;
  final _tips = TextEditingController(), _useTips = TextEditingController();
  List<Map<String, dynamic>> _prices = [];
  String? _error;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map)
      _appId =
          (args['appId'] ?? (args['app'] is Map ? args['app']['id'] : '') ?? '')
              .toString();
    _load();
  }

  @override
  void dispose() {
    _tips.dispose();
    _useTips.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (int.tryParse(_appId) == null) throw Exception('请先选择应用');
      final goods = (await Api.getShopGoods({'appId': _appId}))['data'] as Map;
      final pricing = (await Api.getShopGoodsPrice({'appId': _appId}))['data'];
      dynamic rows = pricing is Map ? pricing['priceJson'] : pricing;
      if (rows is String) rows = jsonDecode(rows);
      if (!mounted) return;
      _status = int.tryParse('${goods['status']}') ?? 1;
      _tips.text = '${goods['tips'] ?? ''}';
      _useTips.text = '${goods['useTips'] ?? ''}';
      _prices = (rows as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    } catch (e) {
      _error = e.toString();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    for (final row in _prices) {
      if ('${row['status']}' == '0' &&
          (num.tryParse('${row['price']}') ?? 0) <= 0) {
        showToast('${row['name']}的售价必须大于 0');
        return;
      }
    }
    setState(() => _saving = true);
    try {
      await Api.saveShopGoods({
        'appId': int.parse(_appId),
        'status': _status,
        'tips': _tips.text,
        'useTips': _useTips.text
      });
      await Api.saveShopGoodsPrice(
          {'appId': int.parse(_appId), 'priceJson': jsonEncode(_prices)});
      showToast('商品设置与价格已保存', success: true);
    } catch (e) {
      showToast('保存未全部完成，请重新读取核对：$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('商品设置')),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(_error!),
                    TextButton(onPressed: _load, child: const Text('重试'))
                  ]))
                : ListView(padding: const EdgeInsets.all(16), children: [
                    SwitchListTile(
                        title: const Text('上架商品'),
                        value: _status == 0,
                        onChanged: _saving
                            ? null
                            : (v) => setState(() => _status = v ? 0 : 1)),
                    TextField(
                        controller: _tips,
                        decoration: const InputDecoration(labelText: '商品说明'),
                        maxLines: 3),
                    TextField(
                        controller: _useTips,
                        decoration: const InputDecoration(labelText: '使用说明'),
                        maxLines: 3),
                    const SizedBox(height: 20),
                    const Text('卡类型与售价'),
                    for (final row in _prices)
                      Card(
                          child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(children: [
                                SwitchListTile(
                                    title: Text('${row['name']}'),
                                    value: '${row['status']}' == '0',
                                    onChanged: _saving
                                        ? null
                                        : (v) => setState(
                                            () => row['status'] = v ? 0 : 1)),
                                TextFormField(
                                    initialValue: '${row['price'] ?? '0'}',
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                            decimal: true),
                                    decoration: const InputDecoration(
                                        labelText: '售价（元）'),
                                    onChanged: (v) => row['price'] = v),
                              ]))),
                    const SizedBox(height: 16),
                    FilledButton(
                        onPressed: _saving ? null : _save,
                        child: Text(_saving ? '保存中…' : '保存设置')),
                  ]),
      );
}
