import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;

class NutritionPage extends StatefulWidget {
  const NutritionPage({super.key});
  @override
  State<NutritionPage> createState() => _NutritionPageState();
}

class _NutritionPageState extends State<NutritionPage> {
  static const meals = ['Bữa sáng', 'Bữa trưa', 'Bữa tối', 'Bữa phụ'];
  static const goals = ['Ăn uống cân bằng', 'Ăn đa dạng', 'Hỗ trợ vận động'];
  static const groups = [
    'Tinh bột',
    'Đạm',
    'Rau củ',
    'Trái cây',
    'Sữa và chế phẩm',
    'Khác',
  ];
  DateTime day = DateTime.now();
  final search = TextEditingController();
  List<Map<String, dynamic>> products = [];
  bool loading = false;
  String? searchError;
  String get dayKey =>
      '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
  DocumentReference<Map<String, dynamic>>? get userDoc {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    return uid == null
        ? null
        : FirebaseFirestore.instance.collection('users').doc(uid);
  }

  DocumentReference<Map<String, dynamic>> get daily =>
      userDoc!.collection('nutritionDays').doc(dayKey);
  void notify(String message) {
    if (mounted)
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> save(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      notify('Không thể lưu dữ liệu: $e');
    }
  }

  Future<void> lookup() async {
    final query = search.text.trim();

    if (query.isEmpty || loading) return;

    setState(() {
      loading = true;
      searchError = null;
      products = [];
    });

    try {
      final response = await http
          .get(
            Uri.https('world.openfoodfacts.org', '/cgi/search.pl', {
              'search_terms': query,
              'search_simple': '1',
              'action': 'process',
              'json': '1',
              'page_size': '30',
              'fields': 'product_name',
            }),
            headers: {'User-Agent': 'HealthTracker-Flutter/1.0'},
          )
          .timeout(const Duration(seconds: 20));

      if (response.statusCode != 200) {
        throw Exception('HTTP ${response.statusCode}');
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;

      final keyword = query.toLowerCase();
      final seen = <String>{};

      final items = (data['products'] as List? ?? [])
          .whereType<Map<String, dynamic>>()
          .where((p) {
            final name = (p['product_name'] ?? '')
                .toString()
                .trim()
                .toLowerCase();

            return name.isNotEmpty && name.contains(keyword) && seen.add(name);
          })
          .toList();

      items.sort((a, b) {
        final nameA = a['product_name'].toString().toLowerCase();

        final nameB = b['product_name'].toString().toLowerCase();

        final rankA = nameA == keyword
            ? 0
            : nameA.startsWith(keyword)
            ? 1
            : 2;

        final rankB = nameB == keyword
            ? 0
            : nameB.startsWith(keyword)
            ? 1
            : 2;

        final rank = rankA.compareTo(rankB);

        return rank != 0 ? rank : nameA.compareTo(nameB);
      });

      if (mounted) {
        setState(() {
          products = items.take(5).toList();

          searchError = products.isEmpty
              ? 'Không tìm thấy thực phẩm phù hợp. '
                    'Bạn có thể nhập món thủ công.'
              : null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          searchError =
              'Không thể tra cứu. Hãy thử lại '
              'hoặc nhập thủ công.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => loading = false);
      }
    }
  }

  Future<void> editMeal({
    String? meal,
    QueryDocumentSnapshot<Map<String, dynamic>>? existing,
    String? food,
  }) async {
    final ref = daily.collection('meals');
    final data = existing?.data() ?? {};
    String name = data['name']?.toString() ?? food ?? '';
    String portion = data['portion']?.toString() ?? '';
    String note = data['note']?.toString() ?? '';
    String selectedMeal = meals.contains(data['meal'])
        ? data['meal'] as String
        : meal ?? meals.first;
    String group = groups.contains(data['group'])
        ? data['group'] as String
        : groups.last;
    final form = GlobalKey<FormState>();
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: Text(existing == null ? 'Thêm món ăn' : 'Chỉnh sửa món ăn'),
          content: SingleChildScrollView(
            child: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    initialValue: name,
                    onChanged: (v) => name = v,
                    decoration: const InputDecoration(labelText: 'Tên món ăn'),
                    validator: (v) =>
                        (v ?? '').trim().isEmpty ? 'Nhập tên món ăn' : null,
                  ),
                  TextFormField(
                    initialValue: portion,
                    onChanged: (v) => portion = v,
                    decoration: const InputDecoration(
                      labelText: 'Khẩu phần (ví dụ: 1 tô)',
                    ),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: selectedMeal,
                    decoration: const InputDecoration(labelText: 'Bữa ăn'),
                    items: meals
                        .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                        .toList(),
                    onChanged: (v) => update(() => selectedMeal = v!),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: group,
                    decoration: const InputDecoration(
                      labelText: 'Nhóm thực phẩm',
                    ),
                    items: groups
                        .map((g) => DropdownMenuItem(value: g, child: Text(g)))
                        .toList(),
                    onChanged: (v) => update(() => group = v!),
                  ),
                  TextFormField(
                    initialValue: note,
                    onChanged: (v) => note = v,
                    decoration: const InputDecoration(labelText: 'Ghi chú'),
                    maxLines: 2,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () {
                if (form.currentState?.validate() == true) {
                  FocusScope.of(ctx).unfocus();
                  Navigator.pop(ctx, {
                    'name': name.trim(),
                    'portion': portion.trim(),
                    'note': note.trim(),
                    'meal': selectedMeal,
                    'group': group,
                  });
                }
              },
              child: const Text('Lưu'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (result != null)
      await save(() async {
        if (existing == null) {
          await ref.add({...result, 'createdAt': FieldValue.serverTimestamp()});
        } else {
          await existing.reference.update(result);
        }
        notify('Đã lưu món ăn');
      });
  }

  Future<void> remove(QueryDocumentSnapshot<Map<String, dynamic>> doc) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xóa món ăn?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (yes == true) await save(doc.reference.delete);
  }

  Widget section(String title, Widget child) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    ),
  );
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = userDoc;
    if (user == null)
      return const Center(child: Text('Vui lòng đăng nhập để lưu nhật ký.'));
    final dateRef = daily;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Dinh dưỡng',
          style: Theme.of(context).textTheme.headlineMedium
              ?.copyWith(fontWeight: FontWeight.bold),
        ),
        const Text('Nhật ký bữa ăn và chăm sóc sức khỏe mỗi ngày'),
        const SizedBox(height: 16),
        section(
          'Nhật ký theo ngày',
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                onPressed: () => setState(
                  () => day = DateTime(day.year, day.month, day.day - 1),
                ),
                icon: const Icon(Icons.chevron_left),
              ),
              TextButton.icon(
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: day,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100),
                  );
                  if (picked != null && mounted) setState(() => day = picked);
                },
                icon: const Icon(Icons.calendar_today),
                label: Text('${day.day}/${day.month}/${day.year}'),
              ),
              IconButton(
                onPressed: () => setState(
                  () => day = DateTime(day.year, day.month, day.day + 1),
                ),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ),
        StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: user.snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError) return const Text('Không thể tải mục tiêu.');
            final raw = snapshot.data?.data()?['nutritionGoal'];
            final goal = goals.contains(raw) ? raw as String : goals.first;
            final suggestion = goal == goals[1]
                ? 'Thử kết hợp các loại rau, trái cây, đậu và ngũ cốc khác nhau.'
                : goal == goals[2]
                ? 'Ăn đều đặn, kết hợp tinh bột, đạm và nước uống để hỗ trợ vận động.'
                : 'Kết hợp tinh bột, thực phẩm giàu đạm, rau củ và trái cây trong ngày.';
            return section(
              'Mục tiêu dinh dưỡng',
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButton<String>(
                    isExpanded: true,
                    value: goal,
                    items: goals
                        .map((g) => DropdownMenuItem(value: g, child: Text(g)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null)
                        save(
                          () => user.set({
                            'nutritionGoal': v,
                          }, SetOptions(merge: true)),
                        );
                    },
                  ),
                  Text(suggestion),
                  const SizedBox(height: 8),
                  const Text(
                    'Gợi ý: sáng bánh mì và trứng; trưa cơm, cá và rau; tối cơm, đậu phụ và canh; bữa phụ sữa chua hoặc trái cây.',
                  ),
                ],
              ),
            );
          },
        ),
        StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: dateRef.snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError)
              return const Text('Không thể tải nhật ký nước.');
            final count =
                (snapshot.data?.data()?['waterCups'] as num?)?.toInt() ?? 0;
            return section(
              'Nước uống',
              Row(
                children: [
                  const Icon(Icons.water_drop, color: Colors.blue),
                  const SizedBox(width: 8),
                  Expanded(child: Text('$count ly đã ghi nhận')),
                  IconButton(
                    onPressed: count > 0
                        ? () => save(() async {
                            await FirebaseFirestore.instance.runTransaction((
                              tx,
                            ) async {
                              final s = await tx.get(dateRef);
                              final n =
                                  (s.data()?['waterCups'] as num?)?.toInt() ??
                                  0;
                              tx.set(dateRef, {
                                'waterCups': n > 0 ? n - 1 : 0,
                              }, SetOptions(merge: true));
                            });
                          })
                        : null,
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                  IconButton(
                    onPressed: () => save(
                      () => dateRef.set({
                        'waterCups': FieldValue.increment(1),
                      }, SetOptions(merge: true)),
                    ),
                    icon: const Icon(Icons.add_circle_outline),
                  ),
                ],
              ),
            );
          },
        ),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: dateRef.collection('meals').orderBy('createdAt').snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError)
              return Text('Không thể tải bữa ăn: ${snapshot.error}');
            if (!snapshot.hasData)
              return const Center(child: CircularProgressIndicator());
            final docs = snapshot.data!.docs;
            return Column(
              children: [
                section(
                  'Tổng quan hôm nay',
                  Text(
                    '${docs.length} món đã ghi nhận • ${docs.map((d) => d.data()['meal']).toSet().length} nhóm bữa ăn',
                  ),
                ),
                ...meals.map(
                  (meal) => section(
                    meal,
                    Column(
                      children: [
                        ...docs.where((d) => d.data()['meal'] == meal).map((d) {
                          final item = d.data();
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.restaurant_menu),
                            title: Text('${item['name']}'),
                            subtitle: Text(
                              [item['portion'], item['group'], item['note']]
                                  .where(
                                    (v) => v != null && v.toString().isNotEmpty,
                                  )
                                  .join(' • '),
                            ),
                            onTap: () => editMeal(existing: d),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => remove(d),
                            ),
                          );
                        }),
                        OutlinedButton.icon(
                          onPressed: () => editMeal(meal: meal),
                          icon: const Icon(Icons.add),
                          label: const Text('Thêm món ăn'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
        section(
          'Tra cứu thực phẩm',
          Column(
            children: [
              TextField(
                controller: search,
                decoration: const InputDecoration(
                  hintText: 'Tên thực phẩm (ví dụ: yogurt)',
                  prefixIcon: Icon(Icons.search),
                ),
                onSubmitted: (_) => lookup(),
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: loading ? null : lookup,
                child: const Text('Tìm kiếm'),
              ),
              if (loading) const LinearProgressIndicator(),
              if (searchError != null) Text(searchError!),
              ...products.map((p) {
                return ListTile(
                  title: Text('${p['product_name']}'),
                  trailing: IconButton(
                    icon: const Icon(Icons.add_circle_outline),
                    onPressed: () =>
                        editMeal(food: p['product_name'].toString()),
                  ),
                );
              }),
              const Text(
                'Nguồn: Open Food Facts. Dữ liệu có thể thiếu hoặc chưa chính xác.',
              ),
            ],
          ),
        ),
      ],
    );
  }
}
