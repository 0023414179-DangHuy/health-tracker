import 'dart:async';

import 'package:audioplayers/audioplayers.dart';

import 'workout_notifier.dart';

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import 'package:firebase_auth/firebase_auth.dart';

// ============================================================
// DATABASE
// ============================================================

class WorkoutDatabase {
  static Database? _database;

  static Future<Database> get database async {
    if (_database != null) return _database!;

    final dbPath = await getDatabasesPath();

    _database = await openDatabase(
      p.join(dbPath, 'workout_database.db'),
      version: 4,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        // Bảng cũ: giữ lại dữ liệu đã có, không tự gán ngày tập giả.
        await db.execute('''
          CREATE TABLE workouts (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            sets INTEGER NOT NULL,
            reps INTEGER NOT NULL,
            calories REAL NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE health_profile (
            id INTEGER PRIMARY KEY,
            name TEXT NOT NULL,
            age INTEGER NOT NULL,
            height REAL NOT NULL,
            weight REAL NOT NULL,
            goal TEXT NOT NULL
          )
        ''');

        await _createSessionTables(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS health_profile (
              id INTEGER PRIMARY KEY,
              name TEXT NOT NULL,
              age INTEGER NOT NULL,
              height REAL NOT NULL,
              weight REAL NOT NULL,
              goal TEXT NOT NULL
            )
          ''');
        }

        if (oldVersion < 3) {
          await _createSessionTables(db);
        }

        // Bổ sung thời gian vận động cho từng bài tập.
        // Dữ liệu cũ được giữ nguyên và mặc định thời gian là 0 phút.
        if (oldVersion >= 3 && oldVersion < 4) {
          await db.execute('''
            ALTER TABLE session_exercises
            ADD COLUMN duration_minutes REAL NOT NULL DEFAULT 0
          ''');
        }
      },
    );

    return _database!;
  }

  static Future<void> _createSessionTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS workout_sessions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id TEXT NOT NULL,
        session_date TEXT NOT NULL,
        completed INTEGER NOT NULL DEFAULT 0,
        completed_at TEXT,
        total_calories REAL NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS session_exercises (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        session_id INTEGER NOT NULL,
        name TEXT NOT NULL,
        sets INTEGER NOT NULL,
        reps INTEGER NOT NULL,
        calories REAL NOT NULL,
        duration_minutes REAL NOT NULL DEFAULT 0,
        FOREIGN KEY (session_id)
          REFERENCES workout_sessions(id)
          ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_sessions_user_date
      ON workout_sessions(user_id, session_date)
    ''');
  }

  static String? get _userId => FirebaseAuth.instance.currentUser?.uid;

  static String _dateKey(DateTime date) {
    final d = DateTime(date.year, date.month, date.day);
    return '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }

  // ------------------------------------------------------------
  // BUỔI TẬP
  // ------------------------------------------------------------

  static Future<int> createSession(DateTime date) async {
    final uid = _userId;
    if (uid == null) {
      throw Exception('Bạn chưa đăng nhập.');
    }

    final db = await database;
    return db.insert('workout_sessions', {
      'user_id': uid,
      'session_date': _dateKey(date),
      'completed': 0,
      'completed_at': null,
      'total_calories': 0.0,
    });
  }

  static Future<List<Map<String, dynamic>>> getSessions({
    bool? completed,
  }) async {
    final uid = _userId;
    if (uid == null) return [];

    final db = await database;

    String where = 'user_id = ?';
    final args = <Object?>[uid];

    if (completed != null) {
      where += ' AND completed = ?';
      args.add(completed ? 1 : 0);
    }

    return db.query(
      'workout_sessions',
      where: where,
      whereArgs: args,
      orderBy: 'session_date DESC, id DESC',
    );
  }

  static Future<Map<String, dynamic>?> getSession(int sessionId) async {
    final uid = _userId;
    if (uid == null) return null;

    final db = await database;
    final rows = await db.query(
      'workout_sessions',
      where: 'id = ? AND user_id = ?',
      whereArgs: [sessionId, uid],
      limit: 1,
    );

    return rows.isEmpty ? null : rows.first;
  }

  // ------------------------------------------------------------
  // BÀI TẬP TRONG BUỔI
  // ------------------------------------------------------------

  static Future<List<Map<String, dynamic>>> getExercises(int sessionId) async {
    final uid = _userId;
    if (uid == null) return [];

    final db = await database;

    // Kiểm tra buổi tập thuộc tài khoản đang đăng nhập.
    final session = await getSession(sessionId);
    if (session == null) return [];

    return db.query(
      'session_exercises',
      where: 'session_id = ?',
      whereArgs: [sessionId],
      orderBy: 'id ASC',
    );
  }

  static Future<int> insertExercise(
    int sessionId,
    Map<String, dynamic> data,
  ) async {
    final session = await getSession(sessionId);
    if (session == null) {
      throw Exception('Không tìm thấy buổi tập của tài khoản này.');
    }
    if (session['completed'] == 1) {
      throw Exception('Buổi tập đã hoàn thành, không thể thêm bài.');
    }

    final db = await database;
    return db.insert('session_exercises', {'session_id': sessionId, ...data});
  }

  static Future<int> updateExercise(
    int sessionId,
    int exerciseId,
    Map<String, dynamic> data,
  ) async {
    final session = await getSession(sessionId);
    if (session == null || session['completed'] == 1) {
      throw Exception('Buổi tập không tồn tại hoặc đã hoàn thành.');
    }

    final db = await database;
    return db.update(
      'session_exercises',
      data,
      where: 'id = ? AND session_id = ?',
      whereArgs: [exerciseId, sessionId],
    );
  }

  static Future<int> deleteExercise(int sessionId, int exerciseId) async {
    final session = await getSession(sessionId);
    if (session == null || session['completed'] == 1) {
      throw Exception('Buổi tập không tồn tại hoặc đã hoàn thành.');
    }

    final db = await database;
    return db.delete(
      'session_exercises',
      where: 'id = ? AND session_id = ?',
      whereArgs: [exerciseId, sessionId],
    );
  }

  // ------------------------------------------------------------
  // HOÀN THÀNH / XÓA BUỔI TẬP
  // ------------------------------------------------------------

  static Future<void> completeSession(int sessionId) async {
    final session = await getSession(sessionId);
    if (session == null) {
      throw Exception('Không tìm thấy buổi tập.');
    }
    if (session['completed'] == 1) return;

    final db = await database;

    await db.transaction((txn) async {
      final exercises = await txn.query(
        'session_exercises',
        where: 'session_id = ?',
        whereArgs: [sessionId],
      );

      if (exercises.isEmpty) {
        throw Exception('Hãy thêm ít nhất một bài tập trước khi hoàn thành.');
      }

      final totalCalories = exercises.fold<double>(
        0,
        (sum, item) => sum + ((item['calories'] as num?)?.toDouble() ?? 0),
      );

      await txn.update(
        'workout_sessions',
        {
          'completed': 1,
          'completed_at': DateTime.now().toIso8601String(),
          'total_calories': totalCalories,
        },
        where: 'id = ? AND user_id = ? AND completed = 0',
        whereArgs: [sessionId, _userId],
      );
    });
  }

  static Future<int> deleteSession(int sessionId) async {
    final session = await getSession(sessionId);
    if (session == null) return 0;
    if (session['completed'] == 1) {
      throw Exception('Không thể xóa buổi tập đã hoàn thành.');
    }

    final db = await database;
    return db.delete(
      'workout_sessions',
      where: 'id = ? AND user_id = ?',
      whereArgs: [sessionId, _userId],
    );
  }

  // Dữ liệu tương thích với HealthDashboard hiện tại:
  // mỗi phần tử là một BUỔI đã hoàn thành, calories là tổng calo buổi đó.
  static Future<List<Map<String, dynamic>>> getWorkouts() async {
    final sessions = await getSessions(completed: true);

    return sessions.map((session) {
      return {
        'id': session['id'],
        'name': 'Buổi tập ${session['session_date']}',
        'calories': session['total_calories'] ?? 0,
        'session_date': session['session_date'],
      };
    }).toList();
  }

  // Thống kê 7 ngày gần nhất, tính từ thứ Hai đến Chủ nhật của tuần hiện tại.
  static Future<List<Map<String, dynamic>>> getWeeklyStats({
    DateTime? referenceDate,
  }) async {
    final uid = _userId;
    if (uid == null) return [];

    final db = await database;
    final now = referenceDate ?? DateTime.now();
    final monday = DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(Duration(days: now.weekday - 1));
    final sunday = monday.add(const Duration(days: 6));

    final rows = await db.query(
      'workout_sessions',
      where: '''
        user_id = ?
        AND completed = 1
        AND session_date >= ?
        AND session_date <= ?
      ''',
      whereArgs: [uid, _dateKey(monday), _dateKey(sunday)],
    );

    final result = <Map<String, dynamic>>[];

    for (int i = 0; i < 7; i++) {
      final day = monday.add(Duration(days: i));
      final key = _dateKey(day);
      final daySessions = rows.where((row) => row['session_date'] == key);

      final calories = daySessions.fold<double>(
        0,
        (sum, row) => sum + ((row['total_calories'] as num?)?.toDouble() ?? 0),
      );

      result.add({
        'date': key,
        'label': ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'][i],
        'sessions': daySessions.length,
        'calories': calories,
      });
    }

    return result;
  }

  // ------------------------------------------------------------
  // HỒ SƠ CŨ - GIỮ LẠI ĐỂ KHÔNG PHÁ VỠ CODE ĐANG DÙNG
  // ------------------------------------------------------------

  static Future<Map<String, dynamic>?> getProfile() async {
    final db = await database;
    final result = await db.query(
      'health_profile',
      where: 'id = ?',
      whereArgs: [1],
      limit: 1,
    );

    return result.isEmpty ? null : result.first;
  }

  static Future<void> saveProfile(Map<String, dynamic> data) async {
    final db = await database;

    await db.insert('health_profile', {
      'id': 1,
      ...data,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }
}

// ============================================================
// WORKOUT PAGE
// ============================================================

class WorkoutPage extends StatefulWidget {
  const WorkoutPage({super.key});

  @override
  State<WorkoutPage> createState() => _WorkoutPageState();
}

class _WorkoutPageState extends State<WorkoutPage> {
  List<Map<String, dynamic>> sessions = [];
  bool isLoading = true;
  String filter = 'all';
  String search = '';

  static const int pageSize = 5;
  int currentPage = 1;
  Timer? restTimer;

  final AudioPlayer restAlarmPlayer = AudioPlayer();

  bool restSoundEnabled = true;
  bool restVibrationEnabled = true;

  Future<void> playRestAlarm() async {
    if (restSoundEnabled) {
      try {
        await restAlarmPlayer.stop();
        await restAlarmPlayer.setVolume(1.0);
        await restAlarmPlayer.play(AssetSource('nature/rest_alarm.wav'));
      } catch (e) {
        debugPrint('Rest alarm error: $e');
      }
    }

    if (restVibrationEnabled) {
      try {
        await HapticFeedback.vibrate();
      } catch (_) {}
    }
  }

  int remaining = 60;
  DateTime? restDeadline;
  bool get resting => restTimer?.isActive ?? false;

  @override
  void dispose() {
    restTimer?.cancel();
    unawaited(restAlarmPlayer.dispose());
    super.dispose();
  }

  void toggleRest() {
    if (resting) {
      restTimer?.cancel();
      setState(() {});
      return;
    }
    if (remaining == 0) remaining = 60;
    restDeadline = DateTime.now().add(Duration(seconds: remaining));
    restTimer = Timer.periodic(const Duration(milliseconds: 250), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final left =
          (restDeadline!.difference(DateTime.now()).inMilliseconds / 1000)
              .ceil();
      setState(() => remaining = left > 0 ? left : 0);
      if (left <= 0) {
        timer.cancel();
        unawaited(playRestAlarm());

        _showMessage('Đã hết giờ hẹn. Bạn có thể nghỉ thêm nếu cần.');
      }
    });
    setState(() {});
  }

  Widget restCard() => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Đồng hồ nghỉ',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const Text('Nghỉ thêm bất cứ khi nào bạn cần.'),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${(remaining ~/ 60).toString().padLeft(2, '0')}:${(remaining % 60).toString().padLeft(2, '0')}',
                  style: const TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              IconButton(
                tooltip: resting ? 'Tạm dừng' : 'Bắt đầu',
                onPressed: toggleRest,
                icon: Icon(
                  resting ? Icons.pause_circle : Icons.play_circle,
                  size: 36,
                ),
              ),
              IconButton(
                tooltip: 'Đặt lại',
                onPressed: () {
                  restTimer?.cancel();
                  setState(() => remaining = 60);
                },
                icon: const Icon(Icons.restart_alt),
              ),
            ],
          ),
          const Divider(),

          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.volume_up),
            title: const Text('Âm thanh hết giờ'),
            value: restSoundEnabled,
            onChanged: (value) {
              setState(() => restSoundEnabled = value);
            },
          ),

          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.vibration),
            title: const Text('Rung khi hết giờ'),
            value: restVibrationEnabled,
            onChanged: (value) {
              setState(() => restVibrationEnabled = value);
            },
          ),

          OutlinedButton.icon(
            onPressed: restSoundEnabled || restVibrationEnabled
                ? playRestAlarm
                : null,
            icon: const Icon(Icons.notifications_active_outlined),
            label: const Text('Thử thông báo'),
          ),

          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [30, 60, 120, 300]
                .map(
                  (seconds) => ActionChip(
                    label: Text('$seconds giây'),
                    onPressed: () {
                      restTimer?.cancel();
                      setState(() => remaining = seconds);
                    },
                  ),
                )
                .toList(),
          ),
        ],
      ),
    ),
  );

  @override
  void initState() {
    super.initState();
    loadSessions();
  }

  Future<void> loadSessions() async {
    try {
      final data = await WorkoutDatabase.getSessions();

      if (!mounted) return;
      setState(() {
        sessions = data;
        currentPage = activePage;
        isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => isLoading = false);
      _showMessage('Không thể tải buổi tập: $e');
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  String _formatDate(String value) {
    final date = DateTime.tryParse(value);
    if (date == null) return value;

    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }

  Future<void> createSession() async {
    final selectedDate = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      helpText: 'Chọn ngày tập',
    );

    if (selectedDate == null) return;

    try {
      await WorkoutDatabase.createSession(selectedDate);
      await loadSessions();
      _showMessage('Đã tạo buổi tập mới.');
    } catch (e) {
      _showMessage('Không thể tạo buổi tập: $e');
    }
  }

  Future<void> showExerciseDialog({
    required int sessionId,
    Map<String, dynamic>? exercise,
  }) async {
    final isEditing = exercise != null;
    final data = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _WorkoutExerciseDialog(exercise: exercise),
    );
    if (!mounted || data == null) return;
    try {
      if (exercise != null) {
        await WorkoutDatabase.updateExercise(
          sessionId,
          exercise['id'] as int,
          data,
        );
      } else {
        await WorkoutDatabase.insertExercise(sessionId, data);
      }
      if (!mounted) return;
      await loadSessions();
      _showMessage(
        isEditing ? 'Đã cập nhật bài tập.' : 'Đã lưu bài tập thành công!',
      );
    } catch (e) {
      _showMessage('Lỗi lưu bài tập: $e');
    }
  }

  Future<void> deleteExercise(int sessionId, int exerciseId) async {
    try {
      await WorkoutDatabase.deleteExercise(sessionId, exerciseId);
      await loadSessions();
    } catch (e) {
      _showMessage('Không thể xóa bài tập: $e');
    }
  }

  Future<void> completeSession(int sessionId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Hoàn thành buổi tập?'),
        content: const Text(
          'Sau khi hoàn thành, buổi tập sẽ được ghi vào thống kê. '
          'Bạn sẽ không thể sửa các bài tập trong buổi này.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Tiếp tục tập'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Hoàn thành'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      await WorkoutDatabase.completeSession(sessionId);
      WorkoutNotifier.notifyChanged();
      await loadSessions();
      _showMessage('Đã hoàn thành buổi tập!');
    } catch (e) {
      _showMessage(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> deleteSession(int sessionId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Xóa buổi tập'),
        content: const Text(
          'Bạn có chắc muốn xóa buổi tập chưa hoàn thành này?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      await WorkoutDatabase.deleteSession(sessionId);
      await loadSessions();
      _showMessage('Đã xóa buổi tập.');
    } catch (e) {
      _showMessage('Không thể xóa buổi tập: $e');
    }
  }

  Future<List<Map<String, dynamic>>> _loadExercises(int sessionId) {
    return WorkoutDatabase.getExercises(sessionId);
  }

  Widget _sessionCard(Map<String, dynamic> session) {
    final sessionId = session['id'] as int;
    final completed = session['completed'] == 1;
    final date = session['session_date'].toString();

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        key: ValueKey(sessionId),
        initiallyExpanded: false,
        leading: CircleAvatar(
          backgroundColor: completed
              ? Colors.green.withValues(alpha: 0.12)
              : Colors.teal.withValues(alpha: 0.12),
          child: Icon(
            completed ? Icons.check_circle : Icons.fitness_center,
            color: completed ? Colors.green : Colors.teal,
          ),
        ),
        title: Text(
          'Buổi tập ${_formatDate(date)}',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text(completed ? 'Đã hoàn thành' : 'Đang thực hiện'),
        children: [
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _loadExercises(sessionId),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator()),
                );
              }

              if (snapshot.hasError)
                return const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Không thể tải bài tập.'),
                );
              final exercises = snapshot.data ?? [];

              if (exercises.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Chưa có bài tập trong buổi này.'),
                );
              }

              return Column(
                children: exercises.map((exercise) {
                  return ListTile(
                    leading: const Icon(Icons.sports_gymnastics),
                    title: Text(exercise['name'].toString()),
                    subtitle: Text(
                      '${exercise['sets']} hiệp × ${exercise['reps']} lần'
                      '\nThời gian: ${exercise['duration_minutes'] ?? 0} phút'
                      ' • ${exercise['calories']} kcal',
                    ),
                    trailing: completed
                        ? null
                        : PopupMenuButton<String>(
                            onSelected: (value) {
                              if (value == 'edit') {
                                showExerciseDialog(
                                  sessionId: sessionId,
                                  exercise: exercise,
                                );
                              } else if (value == 'delete') {
                                deleteExercise(
                                  sessionId,
                                  exercise['id'] as int,
                                );
                              }
                            },
                            itemBuilder: (context) => const [
                              PopupMenuItem(value: 'edit', child: Text('Sửa')),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text('Xóa'),
                              ),
                            ],
                          ),
                  );
                }).toList(),
              );
            },
          ),
          if (!completed) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => showExerciseDialog(sessionId: sessionId),
                      icon: const Icon(Icons.add),
                      label: const Text('Thêm bài tập'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Xóa buổi tập',
                    onPressed: () => deleteSession(sessionId),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => completeSession(sessionId),
                  icon: const Icon(Icons.check_circle_outline),
                  label: const Text('Hoàn thành buổi tập'),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  int get totalPages {
    final count = visibleSessions.length;
    return count == 0 ? 1 : (count / pageSize).ceil();
  }

  int get activePage => currentPage.clamp(1, totalPages).toInt();

  List<Map<String, dynamic>> get paginatedSessions {
    return visibleSessions
        .skip((activePage - 1) * pageSize)
        .take(pageSize)
        .toList();
  }

  Widget paginationBar() {
    final total = visibleSessions.length;

    if (total == 0) return const SizedBox.shrink();

    final start = (activePage - 1) * pageSize + 1;
    final end = start + paginatedSessions.length - 1;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        children: [
          Text(
            'Hiển thị $start - $end / $total buổi tập',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton.outlined(
                tooltip: 'Trang đầu',
                onPressed: activePage > 1
                    ? () => setState(() => currentPage = 1)
                    : null,
                icon: const Icon(Icons.first_page),
              ),
              const SizedBox(width: 4),
              IconButton.outlined(
                tooltip: 'Trang trước',
                onPressed: activePage > 1
                    ? () => setState(() => currentPage = activePage - 1)
                    : null,
                icon: const Icon(Icons.chevron_left),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  '$activePage / $totalPages',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              IconButton.outlined(
                tooltip: 'Trang sau',
                onPressed: activePage < totalPages
                    ? () => setState(() => currentPage = activePage + 1)
                    : null,
                icon: const Icon(Icons.chevron_right),
              ),
              const SizedBox(width: 4),
              IconButton.outlined(
                tooltip: 'Trang cuối',
                onPressed: activePage < totalPages
                    ? () => setState(() => currentPage = totalPages)
                    : null,
                icon: const Icon(Icons.last_page),
              ),
            ],
          ),
        ],
      ),
    );
  }

  int get completedCount => sessions.where((s) => s['completed'] == 1).length;

  List<Map<String, dynamic>> get visibleSessions => sessions.where((s) {
    final completed = s['completed'] == 1;
    return (filter == 'all' || (filter == 'done' ? completed : !completed)) &&
        _formatDate(s['session_date'].toString()).contains(search.trim());
  }).toList();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: loadSessions,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  Container(
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF155E75), Color(0xFF0F766E)],
                      ),
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.fitness_center,
                          color: Colors.white,
                          size: 32,
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Nhật ký vận động',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 26,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const Text(
                          'Vận động phù hợp và nghỉ ngơi đầy đủ.',
                          style: TextStyle(color: Colors.white70),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          '${sessions.length} buổi đã lưu  •  $completedCount đã hoàn thành',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: createSession,
                    icon: const Icon(Icons.add),
                    label: const Text('Tạo buổi tập mới'),
                  ),
                  const SizedBox(height: 12),
                  restCard(),
                  const SizedBox(height: 16),
                  const Text(
                    'Lịch sử buổi tập',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    onChanged: (value) => setState(() {
                      search = value;
                      currentPage = 1;
                    }),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Tìm theo ngày (dd/mm/yyyy)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children:
                        {
                              'all': 'Tất cả',
                              'open': 'Chưa hoàn thành',
                              'done': 'Đã hoàn thành',
                            }.entries
                            .map(
                              (e) => ChoiceChip(
                                label: Text(e.value),
                                selected: filter == e.key,
                                onSelected: (_) => setState(() {
                                  filter = e.key;
                                  currentPage = 1;
                                }),
                              ),
                            )
                            .toList(),
                  ),
                  const SizedBox(height: 12),
                  if (visibleSessions.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: Text('Không có buổi tập phù hợp.')),
                    ),
                  ...paginatedSessions.map(_sessionCard),
                  paginationBar(),
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: ListTile(
                        leading: Icon(Icons.favorite_border),
                        title: Text('Lắng nghe cơ thể'),
                        subtitle: Text(
                          'Chọn hoạt động bạn thích. Nghỉ khi mệt hoặc khó chịu; không cần cố hoàn thành mọi buổi tập.',
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class _WorkoutExerciseDialog extends StatefulWidget {
  final Map<String, dynamic>? exercise;
  const _WorkoutExerciseDialog({this.exercise});

  @override
  State<_WorkoutExerciseDialog> createState() => _WorkoutExerciseDialogState();
}

class _WorkoutExerciseDialogState extends State<_WorkoutExerciseDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _sets;
  late final TextEditingController _reps;
  late final TextEditingController _calories;
  late final TextEditingController _duration;
  bool _submitted = false;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(
      text: widget.exercise?['name']?.toString() ?? '',
    );
    _sets = TextEditingController(
      text: widget.exercise?['sets']?.toString() ?? '',
    );
    _reps = TextEditingController(
      text: widget.exercise?['reps']?.toString() ?? '',
    );
    _calories = TextEditingController(
      text: widget.exercise?['calories']?.toString() ?? '',
    );
    _duration = TextEditingController(
      text: widget.exercise?['duration_minutes']?.toString() ?? '',
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _sets.dispose();
    _reps.dispose();
    _calories.dispose();
    _duration.dispose();
    super.dispose();
  }

  String? _positiveInteger(String? value) {
    final n = int.tryParse(value?.trim() ?? '');
    return n == null || n <= 0 ? 'Nhập số nguyên dương' : null;
  }

  double? _parseDecimal(String? value) {
    return double.tryParse((value ?? '').trim().replaceAll(',', '.'));
  }

  String? _validateCalories(String? value) {
    final n = _parseDecimal(value);
    if (n == null || n < 0) {
      return 'Nhập số calo hợp lệ (từ 0 trở lên)';
    }
    return null;
  }

  String? _validateDuration(String? value) {
    final n = _parseDecimal(value);
    if (n == null || n <= 0) {
      return 'Nhập thời gian lớn hơn 0 phút';
    }
    return null;
  }

  void _submit() {
    if (_submitted || !_formKey.currentState!.validate()) return;

    _submitted = true;
    FocusScope.of(context).unfocus();

    Navigator.of(context).pop(<String, dynamic>{
      'name': _name.text.trim(),
      'sets': int.parse(_sets.text.trim()),
      'reps': int.parse(_reps.text.trim()),
      'calories': _parseDecimal(_calories.text)!,
      'duration_minutes': _parseDecimal(_duration.text)!,
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.exercise == null ? 'Thêm bài tập' : 'Sửa bài tập'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(
                  labelText: 'Tên bài tập',
                  prefixIcon: Icon(Icons.fitness_center),
                ),
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Nhập tên bài tập' : null,
              ),
              TextFormField(
                controller: _sets,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Số hiệp',
                  prefixIcon: Icon(Icons.repeat),
                ),
                validator: _positiveInteger,
              ),
              TextFormField(
                controller: _reps,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Số lần mỗi hiệp',
                  prefixIcon: Icon(Icons.format_list_numbered),
                ),
                validator: _positiveInteger,
              ),
              TextFormField(
                controller: _duration,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Thời gian vận động (phút)',
                  hintText: 'Ví dụ: 15 hoặc 15.5',
                  prefixIcon: Icon(Icons.timer_outlined),
                  suffixText: 'phút',
                ),
                validator: _validateDuration,
              ),
              TextFormField(
                controller: _calories,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Calo tiêu thụ (kcal)',
                  hintText: 'Ví dụ: 50 hoặc 75.5',
                  prefixIcon: Icon(Icons.local_fire_department),
                  suffixText: 'kcal',
                ),
                validator: _validateCalories,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Hủy'),
        ),
        ElevatedButton(onPressed: _submit, child: const Text('Lưu bài tập')),
      ],
    );
  }
}
