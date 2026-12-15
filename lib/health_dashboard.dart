import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'workout_page.dart';
import 'workout_notifier.dart';

class HealthDashboard extends StatefulWidget {
  const HealthDashboard({super.key});

  @override
  State<HealthDashboard> createState() => _HealthDashboardState();
}

class _HealthDashboardState extends State<HealthDashboard> {
  late Future<Map<String, dynamic>> _dashboardFuture;

  @override
  void initState() {
    super.initState();
    _dashboardFuture = _loadDashboard();
    WorkoutNotifier.revision.addListener(_onWorkoutChanged);
  }

  void _onWorkoutChanged() {
    if (!mounted) return;

    setState(() {
      _dashboardFuture = _loadDashboard();
    });
  }

  @override
  void dispose() {
    WorkoutNotifier.revision.removeListener(_onWorkoutChanged);
    super.dispose();
  }

  Future<Map<String, dynamic>> _loadDashboard() async {
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null) {
      throw Exception('Bạn chưa đăng nhập.');
    }

    final results = await Future.wait([
      FirebaseFirestore.instance
          .collection('users')
          .doc(currentUser.uid)
          .get(),
      WorkoutDatabase.getWeeklyStats(),
      WorkoutDatabase.getSessions(completed: true),
    ]);

    final profileDoc =
    results[0] as DocumentSnapshot<Map<String, dynamic>>;
    final weeklyStats =
    results[1] as List<Map<String, dynamic>>;
    final completedSessions =
    results[2] as List<Map<String, dynamic>>;

    return {
      'profile': profileDoc.data(),
      'weeklyStats': weeklyStats,
      'completedSessions': completedSessions,
    };
  }

  Future<void> _refresh() async {
    final future = _loadDashboard();
    setState(() => _dashboardFuture = future);
    await future;
  }

  double _number(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? 0;
  }

  Widget _sectionTitle(String title, {String? subtitle}) {
    return Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 12,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _metricCard({
    required IconData icon,
    required String title,
    required String value,
    required String unit,
    required Color color,
  }) {
    return Card(
      elevation: 0,
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 25),
            const SizedBox(height: 10),
            Text(
              title,
              style: const TextStyle(
                fontSize: 12,
                color: Colors.grey,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              unit,
              style: const TextStyle(
                fontSize: 11,
                color: Colors.grey,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _weeklyChart(List<Map<String, dynamic>> stats) {
    final maxCalories = stats.fold<double>(
      0,
          (maxValue, item) {
        final value = _number(item['calories']);
        return value > maxValue ? value : maxValue;
      },
    );

    final totalCalories = stats.fold<double>(
      0,
          (sum, item) => sum + _number(item['calories']),
    );

    final totalSessions = stats.fold<int>(
      0,
          (sum, item) => sum + ((item['sessions'] as num?)?.toInt() ?? 0),
    );

    return Card(
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Calo tiêu hao',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                Text(
                  '${totalCalories.toStringAsFixed(0)} kcal',
                  style: const TextStyle(
                    color: Colors.teal,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              '$totalSessions buổi tập trong tuần',
              style: const TextStyle(
                color: Colors.grey,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              height: 155,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: stats.map((item) {
                  final calories = _number(item['calories']);
                  final ratio = maxCalories <= 0
                      ? 0.0
                      : calories / maxCalories;
                  final barHeight = calories <= 0
                      ? 3.0
                      : (ratio * 105).clamp(8.0, 105.0);

                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(
                            calories > 0
                                ? calories.toStringAsFixed(0)
                                : '',
                            style: const TextStyle(
                              fontSize: 10,
                              color: Colors.grey,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Container(
                            height: barHeight,
                            decoration: BoxDecoration(
                              color: Colors.teal,
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            item['label'].toString(),
                            style: const TextStyle(fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            const Divider(height: 24),
            const Text(
              'Số buổi tập mỗi ngày',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            ...stats.map((item) {
              final count = (item['sessions'] as num?)?.toInt() ?? 0;
              return Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: Row(
                  children: [
                    SizedBox(
                      width: 32,
                      child: Text(
                        item['label'].toString(),
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: LinearProgressIndicator(
                          value: count > 0 ? 1 : 0,
                          minHeight: 8,
                          backgroundColor:
                          Theme.of(context).colorScheme.surfaceContainerHighest,
                          color: Colors.teal,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 45,
                      child: Text(
                        '$count buổi',
                        textAlign: TextAlign.end,
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(Map<String, dynamic> data) {
    final profile = data['profile'] as Map<String, dynamic>?;
    final weeklyStats =
    data['weeklyStats'] as List<Map<String, dynamic>>;
    final completedSessions =
    data['completedSessions'] as List<Map<String, dynamic>>;

    if (profile == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.person_add_alt_1, size: 48, color: Colors.teal),
              const SizedBox(height: 12),
              const Text(
                'Bạn chưa có hồ sơ sức khỏe',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                'Hãy cập nhật hồ sơ để xem các chỉ số sức khỏe.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: () => Navigator.pushNamed(context, '/profile'),
                child: const Text('Cập nhật hồ sơ'),
              ),
            ],
          ),
        ),
      );
    }

    final height = _number(profile['height']);
    final weight = _number(profile['weight']);
    final targetHeight = _number(profile['targetHeight']);
    final targetWeight = _number(profile['targetWeight']);

    final bmi = height > 0 && weight > 0
        ? weight / ((height / 100) * (height / 100))
        : 0.0;

    String bmiStatus;
    if (bmi <= 0) {
      bmiStatus = 'Chưa đủ dữ liệu';
    } else if (bmi < 18.5) {
      bmiStatus = 'Thiếu cân';
    } else if (bmi < 25) {
      bmiStatus = 'Bình thường';
    } else if (bmi < 30) {
      bmiStatus = 'Thừa cân';
    } else {
      bmiStatus = 'Béo phì';
    }

    final weeklyCalories = weeklyStats.fold<double>(
      0,
          (sum, item) => sum + _number(item['calories']),
    );
    final weeklySessions = weeklyStats.fold<int>(
      0,
          (sum, item) => sum + ((item['sessions'] as num?)?.toInt() ?? 0),
    );

    final recentSessions = completedSessions.take(3).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          elevation: 0,
          color: Colors.teal.withValues(alpha: 0.10),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.favorite, color: Colors.teal),
                    SizedBox(width: 8),
                    Text(
                      'CHỈ SỐ BMI CỦA BẠN',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  bmi > 0 ? bmi.toStringAsFixed(1) : '--',
                  style: const TextStyle(
                    fontSize: 42,
                    fontWeight: FontWeight.bold,
                    color: Colors.teal,
                  ),
                ),
                Text(
                  bmiStatus,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 5),
                const Text(
                  'BMI là chỉ số tham khảo, không thay thế đánh giá y tế.',
                  style: TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ],
            ),
          ),
        ),

        _sectionTitle('Tổng quan tuần này'),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          childAspectRatio: 1.35,
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          children: [
            _metricCard(
              icon: Icons.fitness_center,
              title: 'Buổi tập',
              value: '$weeklySessions',
              unit: 'buổi đã hoàn thành',
              color: Colors.teal,
            ),
            _metricCard(
              icon: Icons.local_fire_department,
              title: 'Calo tiêu hao',
              value: weeklyCalories.toStringAsFixed(0),
              unit: 'kcal trong tuần',
              color: Colors.deepOrange,
            ),
          ],
        ),

        _sectionTitle(
          'Hoạt động luyện tập',
          subtitle: 'Thống kê từ thứ Hai đến Chủ nhật',
        ),
        _weeklyChart(weeklyStats),

        _sectionTitle('Chỉ số cơ thể'),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          childAspectRatio: 1.35,
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          children: [
            _metricCard(
              icon: Icons.height,
              title: 'Chiều cao hiện tại',
              value: height > 0 ? height.toStringAsFixed(1) : '--',
              unit: 'cm',
              color: Colors.blue,
            ),
            _metricCard(
              icon: Icons.monitor_weight,
              title: 'Cân nặng hiện tại',
              value: weight > 0 ? weight.toStringAsFixed(1) : '--',
              unit: 'kg',
              color: Colors.orange,
            ),
          ],
        ),

        _sectionTitle('Mục tiêu sức khỏe'),
        Card(
          elevation: 0,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Row(
                  children: [
                    const Icon(Icons.flag, color: Colors.teal),
                    const SizedBox(width: 10),
                    const Expanded(child: Text('Chiều cao mục tiêu')),
                    Text(
                      targetHeight > 0
                          ? '${targetHeight.toStringAsFixed(1)} cm'
                          : 'Chưa đặt',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                const Divider(height: 24),
                Row(
                  children: [
                    const Icon(Icons.track_changes, color: Colors.teal),
                    const SizedBox(width: 10),
                    const Expanded(child: Text('Cân nặng mục tiêu')),
                    Text(
                      targetWeight > 0
                          ? '${targetWeight.toStringAsFixed(1)} kg'
                          : 'Chưa đặt',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),

        if (recentSessions.isNotEmpty) ...[
          _sectionTitle('Buổi tập gần đây'),
          Card(
            elevation: 0,
            child: Column(
              children: recentSessions.map((session) {
                final date =
                DateTime.tryParse(session['session_date'].toString());
                final dateText = date == null
                    ? session['session_date'].toString()
                    : '${date.day.toString().padLeft(2, '0')}/'
                    '${date.month.toString().padLeft(2, '0')}/'
                    '${date.year}';

                return ListTile(
                  leading: const CircleAvatar(
                    child: Icon(Icons.check),
                  ),
                  title: Text('Buổi tập $dateText'),
                  trailing: Text(
                    '${_number(session['total_calories']).toStringAsFixed(0)} kcal',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                );
              }).toList(),
            ),
          ),
        ],

        const SizedBox(height: 20),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>>(
      future: _dashboardFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline, size: 42, color: Colors.red),
                  const SizedBox(height: 10),
                  const Text('Không tải được Dashboard'),
                  const SizedBox(height: 6),
                  Text(
                    '${snapshot.error}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12),
                  ),
                  TextButton(
                    onPressed: _refresh,
                    child: const Text('Thử lại'),
                  ),
                ],
              ),
            ),
          );
        }

        return RefreshIndicator(
          onRefresh: _refresh,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: _buildContent(snapshot.data!),
          ),
        );
      },
    );
  }
}

