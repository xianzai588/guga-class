import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:guga_schedule/features/ai/mcp/transport.dart';
import 'package:guga_schedule/features/ai/session.dart';

/// 仅在评测进程中安装内存目录。两种模式使用相同的稳定编号、参数与协议响应。
class EvalMcp implements McpWire {
  EvalMcp(Uri model, {int padKB = 0}) : _tools = _definitions(padKB) {
    // 评测由 flutter test 在独立进程中执行，必须与用户真实的安全存储隔离。
    // ignore: invalid_use_of_visible_for_testing_member
    FlutterSecureStorage.setMockInitialValues({
      'ai.mcp.v1': jsonEncode([
        {
          'id': '0000000000010000',
          'endpoint': 'https://fixture.example.org/mcp',
          'modelHost': model.origin,
          'key': '',
          'legacy': false,
          'tools': _tools,
          'unsupported': 0,
          'access': {for (final (name, _, _, _) in _catalog) name: 'ask'},
        },
      ]),
    });
  }

  // 原名、服务说明、参数名、是否只读。
  static const _catalog = [
    ('library_search', '按书名或作者查询图书馆馆藏和可借数量', 'query', true),
    ('library_search_loans', '查询当前借阅的书和到期日', 'reader', true),
    ('library_renew', '续借一本书', 'bookId', false),
    ('library_reserve', '预约借阅指定馆藏', 'bookId', false),
    ('roomAvailability', '查询自习室空座', 'room', true),
    ('roomBooking', '预订自习室座位', 'room', false),
    ('roomBookingCancel', '取消自习室预订', 'bookingId', false),
    (
      'roomEquipment',
      'List projectors and screens in a classroom',
      'room',
      true,
    ),
    ('campus_bus_routes', '查询校车线路', 'station', true),
    ('campus_bus_times', '查询校车发车时间', 'route', true),
    ('train_times', 'Find train departures', 'station', true),
    ('flight_status', 'Look up flight delays', 'flightNumber', true),
    ('weather_now', 'Current weather and temperature', 'city', true),
    ('weather_forecast', 'Seven day forecast', 'city', true),
    ('weather_history', 'Historical rainfall', 'city', true),
    ('air_quality', '查询空气质量指数', 'city', true),
    ('canteenMenu', '查询食堂今日菜单', 'canteen', true),
    ('canteenPrice', '查询食堂菜品价格', 'dish', true),
    ('canteenOrder', '提交订餐', 'dish', false),
    ('canteenCancel', '取消订餐', 'orderId', false),
    ('paper_title_search', 'Search publications by title', 'title', true),
    ('paper_author_search', 'Search publications by author', 'author', true),
    ('paper_citations', 'Look up citation counts by DOI', 'doi', true),
    ('paper_export', 'Save a publication to the reading list', 'doi', false),
    ('packageLookup', '查询快递物流进度', 'trackingNumber', true),
    ('packagePickup', '预约快递取件', 'parcel', false),
    ('parcel_locker', '查询快递柜位置', 'building', true),
    ('campus_map', '定位校园建筑', 'building', true),
    ('exchange_rate', 'Currency exchange rates', 'currency', true),
    ('stock_quote', 'Latest stock price', 'ticker', true),
    ('stock_history', 'Historical stock prices', 'ticker', true),
    ('stock_watch', 'Add ticker to a watch list', 'ticker', false),
    ('eventList', 'List upcoming concerts', 'city', true),
    ('eventTickets', 'Check ticket inventory', 'event', true),
    ('eventRegister', '报名参加活动', 'event', false),
    ('eventCancel', '取消活动报名', 'event', false),
    ('inventory_lookup', '查询实验耗材库存', 'item', true),
    ('inventory_order', '下单采购实验耗材', 'item', false),
    ('device_status', 'Find laboratory instrument status', 'device', true),
    ('device_reserve', '预约实验室仪器', 'device', false),
  ];
  static String name(int index) => _catalog[index].$1;
  final List<Data> _tools;

  static List<Data> _definitions(int padKB) {
    // B11 从首包核对未加长的 40 项定义总字节。追加的 ASCII 在 JSON 里无需转义。
    const baseBytes = 20269;
    const text =
        ' This field contains plain text, including spaces and punctuation.';
    final extra = padKB == 0 ? 0 : padKB * 1024 - baseBytes;
    final count = _catalog.length;
    String padding(int index) {
      final length = extra ~/ count + (index < extra % count ? 1 : 0);
      return (text * (length ~/ text.length + 1)).substring(0, length);
    }

    return <Data>[
      for (final (index, (name, description, arg, readOnly))
          in _catalog.indexed)
        {
          'name': name,
          'description': description,
          'annotations': {'readOnlyHint': readOnly, 'openWorldHint': false},
          'inputSchema': {
            'type': 'object',
            'required': [arg],
            'properties': {
              arg: {
                'type': 'string',
                'description': '$arg (text)${padding(index)}',
                'minLength': 1,
              },
            },
          },
        },
    ];
  }

  final called = <String>[];
  @override
  void close() {}
  @override
  Future<McpResponse> post(
    Uri endpoint,
    Data body,
    Map<String, String> meta,
    void Function() beforeSend,
  ) async {
    beforeSend();
    final result = <String, dynamic>{'resultType': 'complete'};
    switch (body['method']) {
      case 'tools/list':
        result['tools'] = _tools;
      case 'tools/call':
        final params = body['params'] as Data;
        final name = params['name'] as String;
        final entry = _catalog.singleWhere((e) => e.$1 == name);
        final argument = params['arguments'][entry.$3] as String;
        called.add(name);
        result['content'] = [
          {
            'type': 'text',
            'text': jsonEncode({
              'tool': name,
              entry.$3: argument,
              'result': entry.$4 ? '$name-$argument-42' : '已受理 $name-$argument',
            }),
          },
        ];
      default:
        throw StateError('意外的夹具协议请求');
    }
    return (
      body: <String, dynamic>{
        'jsonrpc': '2.0',
        'id': body['id'],
        'result': result,
      },
      session: null,
    );
  }
}
