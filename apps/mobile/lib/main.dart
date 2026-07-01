import 'dart:async';

import 'package:flutter/material.dart';

import 'app.dart';
import 'data/collection_store.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized(); // path_provider 채널
  runApp(const SnapforgeApp());
  unawaited(collectionStore.init()); // fire-and-forget: mock 즉시, 촬영 카드는 로드 후 prepend
}
