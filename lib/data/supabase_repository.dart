import 'package:supabase_flutter/supabase_flutter.dart';

import 'models.dart';
import 'repository.dart';

class SupabaseFinanceRepository implements FinanceRepository {
  SupabaseFinanceRepository(this._client);

  final SupabaseClient _client;

  /// Supabase tek istekte en fazla 1000 satır döner; büyük tablolar sayfalanır.
  static const _page = 1000;

  @override
  bool get isDemo => false;

  Future<List<Map<String, dynamic>>> _fetchAll(String table) async {
    final out = <Map<String, dynamic>>[];
    for (var from = 0; ; from += _page) {
      final rows = await _client.from(table).select().order('id').range(from, from + _page - 1);
      out.addAll(rows);
      if (rows.length < _page) return out;
    }
  }

  @override
  Future<FinanceData> loadAll() async {
    final results = await Future.wait([for (final t in Tables.all) _fetchAll(t)]);
    final settings = await _client.from(Tables.settings).select().maybeSingle();
    return financeDataFromRows(settings, {for (var i = 0; i < Tables.all.length; i++) Tables.all[i]: results[i]});
  }

  @override
  Future<void> saveSettings(AppSettings settings) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) throw StateError('Oturum yok');
    await _client.from(Tables.settings).upsert({'user_id': uid, ...settings.toJson()}, onConflict: 'user_id');
  }

  @override
  Future<void> upsert(String table, List<Map<String, dynamic>> rows) async {
    if (rows.isEmpty) return;
    await _client.from(table).upsert(rows);
  }

  @override
  Future<void> delete(String table, String id) async {
    await _client.from(table).delete().eq('id', id);
  }
}
