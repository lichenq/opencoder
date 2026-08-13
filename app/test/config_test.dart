import 'package:flutter_test/flutter_test.dart';
import 'package:opencoder/config.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('save 后 load 往返一致，默认端口 4096', () async {
    SharedPreferences.setMockInitialValues({});
    final store = ConfigStore();
    await store.save(ConnectionConfig(host: '100.96.20.17', port: 4096));
    final loaded = await store.load();
    expect(loaded!.host, '100.96.20.17');
    expect(loaded.port, 4096);
    expect(loaded.baseUrl, 'http://100.96.20.17:4096');
  });

  test('load 空存储返回 null', () async {
    SharedPreferences.setMockInitialValues({});
    final store = ConfigStore();
    expect(await store.load(), isNull);
  });
}
