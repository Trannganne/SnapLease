import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rentcam/core/network/api_client.dart';
import 'package:rentcam/core/network/api_config.dart';
import 'package:rentcam/core/storage/token_storage.dart';
import 'package:rentcam/domain/entities/branch.dart';
import 'package:rentcam/features/branches/domain/branch_repository.dart';
import 'package:rentcam/features/chat/data/chat_history_store.dart';
import 'package:rentcam/features/chat/data/dio_chat_repository.dart';
import 'package:rentcam/features/chat/domain/chat_models.dart';
import 'package:rentcam/features/chat/presentation/chat_availability_cubit.dart';
import 'package:rentcam/features/chat/presentation/chat_availability_sheet.dart';
import 'package:rentcam/features/chat/presentation/chat_cubit.dart';
import 'package:rentcam/features/chat/presentation/chat_page.dart';

import 'chatbot_feature_test.dart' show Adapter, FakeChat, body;

ChatMessage _message(String text, {String role = 'user'}) =>
    ChatMessage(role: role, text: text, at: DateTime.now().toUtc());

Map<String, Object?> _reply() => {
  'text': 'Kết quả tư vấn từ API',
  'products': [
    {
      'maDongMay': 'TEST-MODEL',
      'tenDongMay': 'Máy ảnh thử nghiệm',
      'anhDaiDien': null,
      'giaThueNgay': 250000.5,
      'phanTramGiamGia': 10,
      'tenDanhMuc': 'Máy ảnh',
      'reason': 'Mô tả có nguồn xác minh',
    },
  ],
  'sources': ['Catalog thử nghiệm', 'FAQ thuê máy'],
  'observedAtUtc': '2026-11-01T08:30:00Z',
};

Dio _dio(Future<ResponseBody> Function(RequestOptions) reply) =>
    Dio(BaseOptions(baseUrl: 'https://backend.invalid'))
      ..httpClientAdapter = Adapter(reply);

TypeMatcher<ChatFailure> _failure(String message) => isA<ChatFailure>().having(
  (error) => error.message,
  'message',
  contains(message),
);

class _BlockingHistory extends ChatHistoryStore {
  final clearing = Completer<void>();
  @override
  Future<void> clear(String accountId) async {
    await clearing.future;
    await super.clear(accountId);
  }
}

class _Branches implements BranchRepository {
  @override
  Future<List<Branch>> getBranches() async => const [
    Branch(id: 'BRANCH-A', name: 'Chi nhánh A'),
    Branch(id: 'BRANCH-B', name: 'Chi nhánh B'),
  ];
}

class _AvailabilityChat extends FakeChat {
  int checks = 0;
  Completer<int>? result;
  final requests = <String>[];
  @override
  Future<int> availability(
    String productId,
    String branchId,
    DateTime start,
    DateTime end,
    CancelToken cancel,
  ) async {
    checks++;
    requests.add('$productId/$branchId');
    return result == null ? 2 : result!.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    TokenStorage.sessionCleanups.clear();
    TokenStorage.beforeSessionChange = null;
    await TokenStorage.saveToken('synthetic-A', accountId: 'ACCOUNT-A');
  });
  tearDown(() {
    TokenStorage.sessionCleanups.clear();
    TokenStorage.beforeSessionChange = null;
  });

  group('Initialization and history', () {
    for (final enabled in [true, false]) {
      test('loads account history with enabled=$enabled', () async {
        final history = ChatHistoryStore();
        await history.save('ACCOUNT-A', [
          _message('Câu hỏi của A'),
        ], TokenStorage.generation);
        final cubit = ChatCubit(
          repository: FakeChat()..enabled = enabled,
          history: history,
        );
        addTearDown(cubit.close);
        await cubit.load();
        expect(cubit.state.loading, isFalse);
        expect(cubit.state.enabled, enabled);
        expect(cubit.state.messages.single.text, 'Câu hỏi của A');
        expect(cubit.state.error, enabled ? isNull : 'Chưa bật AI');
      });
    }

    test('saving or clearing A never overwrites cached B', () async {
      final history = ChatHistoryStore();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        history.key('ACCOUNT-B'),
        jsonEncode([_message('Chỉ của B').toJson()]),
      );
      await history.save('ACCOUNT-A', [
        _message('Chỉ của A'),
      ], TokenStorage.generation);
      await history.save('ACCOUNT-B', [
        _message('Ghi nhầm'),
      ], TokenStorage.generation);
      expect((await history.load('ACCOUNT-A')).single.text, 'Chỉ của A');
      expect((await history.load('ACCOUNT-B')).single.text, 'Chỉ của B');
      await history.clear('ACCOUNT-A');
      expect(await history.load('ACCOUNT-A'), isEmpty);
      expect((await history.load('ACCOUNT-B')).single.text, 'Chỉ của B');
      expect(history.key('ACCOUNT-A'), isNot(contains('ACCOUNT-A')));
    });

    test('stale generation cannot repopulate cleared history', () async {
      final history = ChatHistoryStore()..attach();
      final generation = TokenStorage.generation;
      await TokenStorage.saveToken('synthetic-B', accountId: 'ACCOUNT-B');
      await history.save('ACCOUNT-A', [_message('Late A')], generation);
      await history.save('ACCOUNT-B', [_message('Late B')], generation);
      expect(await history.load('ACCOUNT-A'), isEmpty);
      expect(await history.load('ACCOUNT-B'), isEmpty);
    });

    test('opening B never shows the previous account conversation', () async {
      final history = ChatHistoryStore();
      final cubit = ChatCubit(repository: FakeChat(), history: history);
      addTearDown(cubit.close);
      await cubit.load();
      await cubit.send('Câu hỏi A');
      await TokenStorage.saveToken('synthetic-B', accountId: 'ACCOUNT-B');
      expect(cubit.state.messages, isEmpty);
      await cubit.load();
      expect(cubit.state.messages, isEmpty);
      await cubit.send('Câu hỏi B');
      expect((await history.load('ACCOUNT-B')).map((message) => message.text), [
        'Câu hỏi B',
        'Nội dung đã duyệt',
      ]);
      expect(await history.load('ACCOUNT-A'), isEmpty);
    });

    test(
      'corrupt cache is removed without touching other preferences',
      () async {
        final history = ChatHistoryStore();
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(history.key('ACCOUNT-A'), '{invalid');
        await prefs.setString('unrelated', 'keep');
        expect(await history.load('ACCOUNT-A'), isEmpty);
        expect(prefs.containsKey(history.key('ACCOUNT-A')), isFalse);
        expect(prefs.getString('unrelated'), 'keep');
      },
    );

    test('future cache entries beyond five minutes are pruned', () async {
      final now = DateTime.utc(2026, 11, 1);
      final history = ChatHistoryStore(now: () => now);
      await history.save('ACCOUNT-A', [
        ChatMessage(role: 'user', text: 'valid', at: now),
        ChatMessage(
          role: 'user',
          text: 'future',
          at: now.add(const Duration(minutes: 6)),
        ),
      ], TokenStorage.generation);
      expect((await history.load('ACCOUNT-A')).single.text, 'valid');
    });

    test(
      'clearing disabled history keeps the reason and cannot send',
      () async {
        final repo = FakeChat()..enabled = false;
        final cubit = ChatCubit(repository: repo, history: ChatHistoryStore());
        addTearDown(cubit.close);
        await cubit.load();
        await cubit.clearHistory();
        expect(cubit.state.enabled, isFalse);
        expect(cubit.state.error, 'Chưa bật AI');
        await cubit.send('thuê máy');
        expect(repo.calls, 0);
      },
    );
  });

  group('Sending', () {
    test(
      'success trims text, saves both turns and reopens the same history',
      () async {
        final history = ChatHistoryStore();
        final cubit = ChatCubit(repository: FakeChat(), history: history);
        addTearDown(cubit.close);
        await cubit.load();
        await cubit.send('  Cách thuê máy?  ');
        expect(cubit.state.sending, isFalse);
        expect(cubit.state.error, isNull);
        expect(cubit.state.messages.map((message) => message.role), [
          'user',
          'assistant',
        ]);
        expect(cubit.state.messages.first.text, 'Cách thuê máy?');
        final reopened = ChatCubit(repository: FakeChat(), history: history);
        addTearDown(reopened.close);
        await reopened.load();
        expect(
          reopened.state.messages.map((m) => m.toJson()),
          cubit.state.messages.map((m) => m.toJson()),
        );
      },
    );

    test('no duplicate POST while waiting for a reply', () async {
      final repo = FakeChat()..pending = Completer<ChatMessage>();
      final cubit = ChatCubit(repository: repo, history: ChatHistoryStore());
      addTearDown(cubit.close);
      await cubit.load();
      final pending = cubit.send('thuê máy');
      await Future<void>.delayed(Duration.zero);
      expect(cubit.state.sending, isTrue);
      await cubit.send('gửi lần hai');
      expect(repo.calls, 1);
      repo.pending!.complete(_message('Trả lời', role: 'assistant'));
      await pending;
      expect(cubit.state.messages.length, 2);
    });

    test(
      'empty, whitespace and overlong messages never reach repository',
      () async {
        final repo = FakeChat();
        final cubit = ChatCubit(repository: repo, history: ChatHistoryStore());
        addTearDown(cubit.close);
        await cubit.load();
        for (final text in ['', ' \n\t ', 'a' * 1201]) {
          await cubit.send(text);
        }
        expect(repo.calls, 0);
        expect(cubit.state.messages, isEmpty);
        expect(cubit.state.error, contains('1.200'));
        await cubit.send('a' * 1200);
        expect(repo.calls, 1);
      },
    );

    test('disabled status blocks sending', () async {
      final repo = FakeChat()..enabled = false;
      final cubit = ChatCubit(repository: repo, history: ChatHistoryStore());
      addTearDown(cubit.close);
      await cubit.load();
      await cubit.send('thuê máy');
      expect(repo.calls, 0);
      expect(cubit.state.messages, isEmpty);
    });

    test('sending is blocked while history is being cleared', () async {
      final history = _BlockingHistory();
      final repo = FakeChat();
      final cubit = ChatCubit(repository: repo, history: history);
      addTearDown(cubit.close);
      await cubit.load();
      final clear = cubit.clearHistory();
      final send = cubit.send('Không gửi trong khi xóa');
      history.clearing.complete();
      await Future.wait([clear, send]);
      expect(repo.calls, 0);
      expect(cubit.state.messages, isEmpty);
      expect(await history.load('ACCOUNT-A'), isEmpty);
    });
  });

  group('Status connection and shared authentication', () {
    test('default repository uses shared base URL and JWT interceptor', () async {
      final shared = ApiClient.instance;
      final previousAdapter = shared.httpClientAdapter;
      addTearDown(() => shared.httpClientAdapter = previousAdapter);
      var calls = 0;
      shared.httpClientAdapter = Adapter((request) async {
        calls++;
        expect(request.uri, Uri.parse('${ApiConfig.baseUrl}/api/tro-ly/trang-thai'));
        // Only a synthetic credential exists in SharedPreferences in this test.
        expect(request.headers['Authorization'] == 'Bearer synthetic-A', isTrue);
        return body({'enabled': true, 'reason': null}, 200);
      });
      final repo = DioChatRepository();
      expect(identical(repo.dio, shared), isTrue);
      expect((await repo.status(CancelToken())).enabled, isTrue);
      expect(calls, 1);
    });

    for (final status in [400, 500, 502, 503, 504]) {
      test('HTTP $status without loi is a server response, not a connection failure', () async {
        var calls = 0;
        final dio = _dio((_) async {
          calls++;
          return ResponseBody.fromString('Server response', status, headers: {
            Headers.contentTypeHeader: ['text/plain'],
          });
        });
        addTearDown(dio.close);
        await expectLater(
          DioChatRepository(dio: dio).status(CancelToken()),
          throwsA(_failure('HTTP $status').having((error) => error.statusCode, 'HTTP status', status)),
        );
        expect(calls, 1);
      });
    }

    for (final status in [401, 403]) {
      test('authentication HTTP $status preserves backend code', () async {
        final code = status == 401 ? 'AUTH_REQUIRED' : 'CUSTOMER_REQUIRED';
        final dio = _dio((_) async => body({'code': code}, status));
        addTearDown(dio.close);
        await expectLater(
          DioChatRepository(dio: dio).status(CancelToken()),
          throwsA(isA<ChatFailure>()
              .having((error) => error.statusCode, 'HTTP status', status)
              .having((error) => error.code, 'backend code', code)),
        );
      });
    }

    for (final data in <Object?>[null, [], {'enabled': 'true'}, {'enabled': true, 'reason': 123}]) {
      test('malformed status $data has a specific response error', () async {
        final dio = _dio((_) async => body(data ?? 'null', 200));
        addTearDown(dio.close);
        await expectLater(
          DioChatRepository(dio: dio).status(CancelToken()),
          throwsA(_failure('Trạng thái trợ lý từ máy chủ không hợp lệ.')),
        );
      });
    }

    test('invalid JSON status is not presented as a network error', () async {
      final dio = _dio((_) async => ResponseBody.fromString('{broken', 200, headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      }));
      addTearDown(dio.close);
      await expectLater(DioChatRepository(dio: dio).status(CancelToken()),
        throwsA(_failure('không hợp lệ')));
    });

    for (final status in [401, 403]) {
      test('account lookup HTTP $status is mapped before status request', () async {
        await TokenStorage.saveToken('synthetic-unbound');
        final paths = <String>[];
        final dio = _dio((request) async {
          paths.add(request.path);
          return body({}, status);
        });
        addTearDown(dio.close);
        final cubit = ChatCubit(repository: DioChatRepository(dio: dio), history: ChatHistoryStore());
        addTearDown(cubit.close);
        await cubit.load();
        expect(paths, ['/api/auth/me']);
        expect(cubit.state.enabled, isFalse);
        expect(cubit.state.error, contains('đăng nhập lại'));
      });
    }
  });

  group('Schema33 DTO and errors via Dio adapter', () {
    test('status uses the authenticated API path and reads reason', () async {
      final dio = _dio((request) async {
        expect(request.method, 'GET');
        expect(request.path, '/api/tro-ly/trang-thai');
        return body({
          'enabled': false,
          'reason': 'Nguồn kiến thức đang chờ duyệt.',
          'model': 'model-from-backend',
        }, 200);
      });
      addTearDown(dio.close);
      final status = await DioChatRepository(dio: dio).status(CancelToken());
      expect(status.enabled, isFalse);
      expect(status.reason, 'Nguồn kiến thức đang chờ duyệt.');
    });

    test(
      '404 status is unavailable and malformed status is a load failure',
      () async {
        var missing = true;
        final dio = _dio(
          (_) async =>
              body(missing ? {} : {'enabled': 'yes'}, missing ? 404 : 200),
        );
        addTearDown(dio.close);
        final repo = DioChatRepository(dio: dio);
        expect((await repo.status(CancelToken())).enabled, isFalse);
        missing = false;
        final cubit = ChatCubit(repository: repo, history: ChatHistoryStore());
        addTearDown(cubit.close);
        await cubit.load();
        expect(cubit.state.loading, isFalse);
        expect(cubit.state.enabled, isFalse);
        expect(cubit.state.error, isNotNull);
      },
    );

    test(
      'POST parses products/sources and sends the last three user turns in order',
      () async {
        final dio = _dio((request) async {
          expect(request.path, '/api/tro-ly/tin-nhan');
          expect(request.method, 'POST');
          expect(request.receiveTimeout, const Duration(seconds: 25));
          expect(request.data, {
            'message': 'Câu hỏi mới',
            'history': [
              {'role': 'user', 'text': '2'},
              {'role': 'user', 'text': '4'},
              {'role': 'user', 'text': '6'},
            ],
          });
          return body(_reply(), 200);
        });
        addTearDown(dio.close);
        final reply = await DioChatRepository(dio: dio).send('Câu hỏi mới', [
          for (var index = 0; index < 8; index++)
            _message('$index', role: index.isEven ? 'user' : 'assistant'),
        ], CancelToken());
        expect(reply.role, 'assistant');
        expect(reply.text, 'Kết quả tư vấn từ API');
        expect(reply.at, DateTime.utc(2026, 11, 1, 8, 30));
        expect(reply.sources, ['Catalog thử nghiệm', 'FAQ thuê máy']);
        final product = reply.products.single;
        expect(product.id, 'TEST-MODEL');
        expect(product.name, 'Máy ảnh thử nghiệm');
        expect(product.category, 'Máy ảnh');
        expect(product.price, 250000.5);
        expect(product.discount, 10);
        expect(product.reason, 'Mô tả có nguồn xác minh');
        expect(product.product.pricePerDay, contains('250.000,50'));
        expect(product.product.pricePerDay, endsWith('/ngày'));
        expect(ChatMessage.fromJson(reply.toJson()).toJson(), reply.toJson());
      },
    );

    for (final statusCode in [401, 403, 429]) {
      for (final path in ['/api/tro-ly/trang-thai', '/api/tro-ly/tin-nhan']) {
        test(
          '$path HTTP $statusCode ends loading/sending without retry',
          () async {
            var failedCalls = 0;
            final dio = _dio((request) async {
              if (request.path == path) {
                failedCalls++;
                return body({'code': 'AI_QUOTA'}, statusCode);
              }
              return body({'enabled': true, 'reason': null}, 200);
            });
            addTearDown(dio.close);
            final cubit = ChatCubit(
              repository: DioChatRepository(dio: dio),
              history: ChatHistoryStore(),
            );
            addTearDown(cubit.close);
            await cubit.load();
            if (path.endsWith('tin-nhan')) await cubit.send('thuê máy');
            expect(failedCalls, 1);
            expect(cubit.state.loading, isFalse);
            expect(cubit.state.sending, isFalse);
            expect(
              cubit.state.error,
              contains(statusCode == 429 ? 'hạn mức' : 'đăng nhập lại'),
            );
            if (statusCode != 429) {
              expect(cubit.state.enabled, isFalse);
              await cubit.send('không gửi khi hết quyền');
              expect(failedCalls, 1);
            }
          },
        );
      }
    }

    test('CHAT_DISABLED after initialization disables further sends', () async {
      var posts = 0;
      final dio = _dio((request) async {
        if (request.method == 'GET') return body({'enabled': true}, 200);
        posts++;
        return body({
          'code': 'CHAT_DISABLED',
          'loi': 'Trợ lý AI chưa được bật.',
        }, 503);
      });
      addTearDown(dio.close);
      final cubit = ChatCubit(
        repository: DioChatRepository(dio: dio),
        history: ChatHistoryStore(),
      );
      addTearDown(cubit.close);
      await cubit.load();
      await cubit.send('thuê máy');
      expect(cubit.state.error, 'Trợ lý AI chưa được bật.');
      expect(cubit.state.enabled, isFalse);
      await cubit.send('không được gửi tiếp');
      expect(posts, 1);
    });

    for (final type in [
      DioExceptionType.connectionTimeout,
      DioExceptionType.sendTimeout,
      DioExceptionType.receiveTimeout,
      DioExceptionType.connectionError,
    ]) {
      test(
        '$type makes one POST, clears sending and preserves the user turn',
        () async {
          var posts = 0;
          final dio = _dio((request) async {
            if (request.method == 'GET') return body({'enabled': true}, 200);
            posts++;
            throw DioException(requestOptions: request, type: type);
          });
          addTearDown(dio.close);
          final history = ChatHistoryStore();
          final cubit = ChatCubit(
            repository: DioChatRepository(dio: dio),
            history: history,
          );
          addTearDown(cubit.close);
          await cubit.load();
          await cubit.send('thuê máy');
          expect(posts, 1);
          expect(cubit.state.sending, isFalse);
          expect(cubit.state.enabled, isTrue);
          expect(cubit.state.messages.single.role, 'user');
          expect((await history.load('ACCOUNT-A')).single.text, 'thuê máy');
          expect(
            cubit.state.error,
            contains(
              type == DioExceptionType.connectionError
                  ? 'Không kết nối'
                  : 'quá thời gian',
            ),
          );
        },
      );
    }

    for (final error in [
      (
        400,
        'CHAT_INPUT',
        'Tin nhắn không hợp lệ hoặc quá dài (tối đa 1.200 ký tự).',
      ),
      (
        400,
        'CHAT_PRIVATE',
        'Không nhập CCCD, OTP, số điện thoại, email, mật khẩu hoặc token vào trợ lý.',
      ),
      (503, 'AI_UNAVAILABLE', 'AI hiện không phản hồi.'),
      (
        504,
        'AI_TIMEOUT',
        'AI phản hồi quá thời gian. Không tự gửi lại yêu cầu; hãy thử lại sau.',
      ),
    ]) {
      test(
        '${error.$2} preserves the backend error message without retry',
        () async {
          var calls = 0;
          final dio = _dio((_) async {
            calls++;
            return body({'code': error.$2, 'loi': error.$3}, error.$1);
          });
          addTearDown(dio.close);
          await expectLater(
            DioChatRepository(dio: dio).send('thuê máy', [], CancelToken()),
            throwsA(_failure(error.$3)),
          );
          expect(calls, 1);
        },
      );
    }

    for (final invalid
        in <String, Object?>{
          'text': ' ',
          'products': [
            {'maDongMay': '../../payment'},
          ],
          'sources': [123],
          'observedAtUtc': 123,
        }.entries) {
      test(
        'malformed ${invalid.key} is rejected before it reaches presentation',
        () async {
          final data = _reply()..[invalid.key] = invalid.value;
          final dio = _dio((_) async => body(data, 200));
          addTearDown(dio.close);
          await expectLater(
            DioChatRepository(dio: dio).send('thuê máy', [], CancelToken()),
            throwsA(_failure('hợp lệ')),
          );
        },
      );
    }

    test(
      'availability GET keeps local dates and checks exact branch/model/count',
      () async {
        final start = DateTime(2026, 11, 3, 8);
        final end = DateTime(2026, 11, 4, 8);
        final dio = _dio((request) async {
          expect(request.path, '/api/lich-trong');
          expect(request.method, 'GET');
          expect(request.queryParameters, {
            'maDongMay': 'TEST-MODEL',
            'maCuaHang': 'BRANCH-A',
            'ngayBatDau': start.toIso8601String(),
            'ngayKetThuc': end.toIso8601String(),
          });
          return body({...request.queryParameters, 'soLuongConTrong': 2}, 200);
        });
        addTearDown(dio.close);
        expect(
          await DioChatRepository(
            dio: dio,
          ).availability('TEST-MODEL', 'BRANCH-A', start, end, CancelToken()),
          2,
        );
      },
    );
  });

  group('Availability state', () {
    test(
      'only selected branch is queried and an old result is discarded after switching',
      () async {
        final repo = _AvailabilityChat()..result = Completer<int>();
        final cubit = ChatAvailabilityCubit(
          branches: _Branches(),
          repository: repo,
          productId: 'TEST-MODEL',
        );
        addTearDown(cubit.close);
        await cubit.load();
        cubit.select('unknown');
        await cubit.check(DateTime(2026, 11, 3), DateTime(2026, 11, 4));
        expect(repo.checks, 0);
        cubit.select('BRANCH-A');
        final pending = cubit.check(
          DateTime(2026, 11, 3),
          DateTime(2026, 11, 4),
        );
        await cubit.check(DateTime(2026, 11, 3), DateTime(2026, 11, 4));
        expect(repo.checks, 1);
        cubit.select('BRANCH-B');
        repo.result!.complete(9);
        await pending;
        expect(cubit.state.count, isNull);
        repo.result = null;
        await cubit.check(DateTime(2026, 11, 3), DateTime(2026, 11, 4));
        expect(repo.requests, ['TEST-MODEL/BRANCH-A', 'TEST-MODEL/BRANCH-B']);
        expect(cubit.state.count, 2);
        expect(cubit.state.checkedAt, isNotNull);
      },
    );

    test('invalid or UTC periods never query availability', () async {
      final repo = _AvailabilityChat();
      final cubit = ChatAvailabilityCubit(
        branches: _Branches(),
        repository: repo,
        productId: 'TEST-MODEL',
      );
      addTearDown(cubit.close);
      await cubit.load();
      cubit.select('BRANCH-A');
      await cubit.check(DateTime(2026, 11, 4), DateTime(2026, 11, 3));
      await cubit.check(DateTime.utc(2026, 11, 3), DateTime.utc(2026, 11, 4));
      expect(repo.checks, 0);
      expect(cubit.state.error, isNotNull);
      expect(cubit.state.count, isNull);
    });
  });

  testWidgets('overlong draft stays editable when validation rejects sending', (
    tester,
  ) async {
    final repo = FakeChat();
    await tester.pumpWidget(
      MaterialApp(
        home: ChatPage(repository: repo, history: ChatHistoryStore()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    final text = 'a' * 1201;
    await tester.enterText(find.byType(TextField), text);
    await tester.tap(find.text('Gửi'));
    await tester.pump();
    expect(repo.calls, 0);
    expect(find.text('Tin nhắn tối đa 1.200 ký tự.'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      text,
    );
    await tester.pumpWidget(const SizedBox());
  });

  for (final action in ['Chi tiết', 'Kiểm tra lịch trống']) {
    testWidgets(
      'API reply displays products and sources; $action opens the correct model',
      (tester) async {
        tester.view.physicalSize = const Size(390, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final dio = _dio((request) async {
          if (request.method == 'GET') return body({'enabled': true}, 200);
          final reply =
              _reply()
                ..['observedAtUtc'] = DateTime.now().toUtc().toIso8601String();
          return body(reply, 200);
        });
        addTearDown(dio.close);
        // The sheet's existing catalog repository uses ApiClient. Intercept its
        // branch lookup too, so no widget test ever reaches a live backend.
        final catalogDio = ApiClient.instance;
        final originalAdapter = catalogDio.httpClientAdapter;
        catalogDio.httpClientAdapter = Adapter((request) async {
          expect(request.path, '/api/cua-hang');
          return body([
            {'maCuaHang': 'BRANCH-A', 'tenCuaHang': 'Chi nhánh A'},
          ], 200);
        });
        addTearDown(() => catalogDio.httpClientAdapter = originalAdapter);
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder:
                  (_, _) => ChatPage(
                    repository: DioChatRepository(dio: dio),
                    history: ChatHistoryStore(),
                  ),
            ),
            GoRoute(
              path: '/device/:id',
              builder:
                  (_, state) => Scaffold(
                    body: Text('MODEL ${state.pathParameters['id']}'),
                  ),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(MaterialApp.router(routerConfig: router));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.enterText(find.byType(TextField), 'Tư vấn thuê máy');
        await tester.tap(find.text('Gửi'));
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
        expect(find.text('Kết quả tư vấn từ API'), findsOneWidget);
        expect(find.text('Máy ảnh thử nghiệm'), findsOneWidget);
        expect(
          find.text('Nguồn: Catalog thử nghiệm; FAQ thuê máy'),
          findsOneWidget,
        );
        expect(find.text('Sẵn máy'), findsNothing);
        await tester.ensureVisible(find.text(action));
        await tester.tap(find.text(action));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));
        if (action == 'Chi tiết') {
          expect(find.text('MODEL TEST-MODEL'), findsOneWidget);
        } else {
          expect(
            tester
                .widget<ChatAvailabilitySheet>(
                  find.byType(ChatAvailabilitySheet),
                )
                .productId,
            'TEST-MODEL',
          );
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
