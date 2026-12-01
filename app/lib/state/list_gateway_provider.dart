// 列表数据层入口：测试用 override 换成不触网的替身。
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/gateway_factory.dart';
import '../data/list_gateway.dart';

final listGatewayProvider = Provider<ListSource>((ref) => createListSource());
