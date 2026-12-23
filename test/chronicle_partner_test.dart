import 'dart:convert';
import 'dart:typed_data';

import 'package:dnf_helper/data/services/chronicle_engine.dart';
import 'package:dnf_helper/data/services/direct_http_client.dart';
import 'package:dnf_helper/domain/models/account_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Map<String, String> partners;
  late List<String> mutations;
  late bool failVerification;
  late bool rejectBinding;

  ChroniclePartnerSession session(String id, String qq) {
    final account = AccountProfile(
      id: id,
      uin: qq,
      areaId: '1',
      roleId: 'role-$id',
      helperAuth: DnfHelperCredentials(
        userId: id,
        token: 'token-$id',
        uin: qq,
        uniqueRoleId: 'unique-$id',
      ),
    );
    return ChroniclePartnerSession(
      account: account,
      fetcher:
          (
            url, {
            required method,
            required headers,
            body,
            followRedirects = true,
          }) async {
            expect(method, 'POST');
            final uri = Uri.parse(url);
            expect(uri.host, 'dzhu.qq.com');
            final fields = Uri.splitQueryString(body!);
            expect(fields['userId'], id);
            expect(fields['token'], 'token-$id');
            expect(fields['uin'], qq);
            expect(fields['uniqueRoleId'], 'unique-$id');
            expect(
              headers['Clsq-Verify'],
              buildClsqVerifyHeader('token-$id', qq, id),
            );
            final signature = fields.remove('sig');
            expect(signature, signChronicleRequest('POST', uri.path, fields));

            final Map<String, dynamic> response;
            switch (uri.path) {
              case '/yoyo/dnf/getcheatguardbinding':
                response = {
                  'returnCode': 0,
                  'data': {
                    'is_allow_enter': true,
                    'encodeUserId': 'invite-$id',
                  },
                };
              case '/yoyo/dnf/getusertasklist':
                if (failVerification && mutations.isNotEmpty) {
                  throw StateError('mock connection lost');
                }
                final other = partners[id];
                response = {
                  'returnCode': 0,
                  'data': {
                    'hasPartner': other != null,
                    'pUserId': other,
                    if (other != null) 'pEncodeUserId': 'invite-$other',
                  },
                };
              case '/yoyo/dnf/binduserpartner':
                expect(fields['isBind'], '1');
                expect(fields['pEncodeUserId'], 'invite-b');
                mutations.add(id);
                if (!rejectBinding) {
                  partners[id] = 'b';
                  partners['b'] = id;
                }
                response = {'result': rejectBinding ? 101 : 0};
              default:
                fail('Unexpected mock request');
            }
            return HttpResponseData(
              statusCode: 200,
              bytes: Uint8List.fromList(utf8.encode(jsonEncode(response))),
              headers: const {},
            );
          },
    );
  }

  setUp(() {
    partners = {};
    mutations = [];
    failVerification = false;
    rejectBinding = false;
  });

  Future<({bool ok, String message})> bind() => bindChroniclePartners(
    first: session('a', '12345678'),
    second: session('b', '87654321'),
  );

  test(
    'binds with first session and verifies both sides; repeat is idempotent',
    () async {
      expect((await bind()).ok, isTrue);
      expect(partners, {'a': 'b', 'b': 'a'});
      expect(mutations, ['a']);
      expect((await bind()).ok, isTrue);
      expect(mutations, ['a']);
    },
  );

  test('preserves an existing third-party partnership', () async {
    partners['b'] = 'c';
    expect((await bind()).ok, isFalse);
    expect(partners, {'b': 'c'});
    expect(mutations, isEmpty);
  });

  test('does not report success when the official service rejects', () async {
    rejectBinding = true;
    expect((await bind()).ok, isFalse);
    expect(partners, isEmpty);
    expect(mutations, ['a']);
  });

  test(
    'does not claim success without verification after a mutation',
    () async {
      failVerification = true;
      expect((await bind()).ok, isFalse);
      expect(mutations, ['a']);
      failVerification = false;
      expect((await bind()).ok, isTrue);
      expect(mutations, ['a']);
    },
  );
}
