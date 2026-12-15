
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final _formKey = GlobalKey<FormState>();

  final _heightController = TextEditingController();
  final _weightController = TextEditingController();
  final _targetHeightController = TextEditingController();
  final _targetWeightController = TextEditingController();

  DateTime? _dateOfBirth;

  bool _isLoading = true;
  bool _isSaving = false;
  bool _isEditing = false;
  bool _hasProfile = false;

  User? get user => FirebaseAuth.instance.currentUser;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  // Tải hồ sơ từ Firestore
  Future<void> _loadProfile() async {
    final currentUser = user;

    if (currentUser == null) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
      return;
    }

    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(currentUser.uid)
          .get();

      if (doc.exists) {
        final data = doc.data()!;

        _heightController.text =
            (data['height'] ?? '').toString();

        _weightController.text =
            (data['weight'] ?? '').toString();

        _targetHeightController.text =
            (data['targetHeight'] ?? '').toString();

        _targetWeightController.text =
            (data['targetWeight'] ?? '').toString();

        final birthData = data['dateOfBirth'];

        if (birthData is Timestamp) {
          _dateOfBirth = birthData.toDate();
        } else if (birthData is String) {
          _dateOfBirth = DateTime.tryParse(birthData);
        }

        _hasProfile = true;
        _isEditing = false;
      } else {
        // Người dùng đăng nhập lần đầu
        _hasProfile = false;
        _isEditing = true;
      }
    } catch (e) {
      _showMessage('Không thể tải hồ sơ: $e');
    }

    if (mounted) {
      setState(() {
        _isLoading = false;
      });
    }
  }

  // Tính tuổi tự động từ ngày sinh
  int? get _age {
    if (_dateOfBirth == null) return null;

    final today = DateTime.now();

    int age = today.year - _dateOfBirth!.year;

    if (today.month < _dateOfBirth!.month ||
        (today.month == _dateOfBirth!.month &&
            today.day < _dateOfBirth!.day)) {
      age--;
    }

    return age;
  }

  // Hiển thị ngày sinh
  String get _formattedDate {
    if (_dateOfBirth == null) return 'Chưa cập nhật';

    return '${_dateOfBirth!.day.toString().padLeft(2, '0')}/'
        '${_dateOfBirth!.month.toString().padLeft(2, '0')}/'
        '${_dateOfBirth!.year}';
  }

  // Chọn ngày sinh
  Future<void> _selectDate() async {
    if (!_isEditing) return;

    final now = DateTime.now();

    final selectedDate = await showDatePicker(
      context: context,
      initialDate: _dateOfBirth ?? DateTime(now.year - 18),
      firstDate: DateTime(1900),
      lastDate: now,
      helpText: 'Chọn ngày sinh',
      cancelText: 'Hủy',
      confirmText: 'Xác nhận',
    );

    if (selectedDate != null) {
      setState(() {
        _dateOfBirth = selectedDate;
      });
    }
  }

  // Lưu hồ sơ lên Firestore
  Future<void> _saveProfile() async {
    if (!_isEditing || _isSaving) return;

    if (!_formKey.currentState!.validate()) return;

    if (_dateOfBirth == null) {
      _showMessage('Vui lòng chọn ngày sinh');
      return;
    }

    final currentUser = user;

    if (currentUser == null) {
      _showMessage('Bạn chưa đăng nhập');
      return;
    }

    setState(() {
      _isSaving = true;
    });

    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(currentUser.uid)
          .set({
        'name': currentUser.displayName ??
            'Người dùng HealthTracker',
        'email': currentUser.email ?? '',
        'photoURL': currentUser.photoURL,
        'dateOfBirth': Timestamp.fromDate(_dateOfBirth!),
        'height': double.parse(_heightController.text.trim()),
        'weight': double.parse(_weightController.text.trim()),
        'targetHeight':
        double.parse(_targetHeightController.text.trim()),
        'targetWeight':
        double.parse(_targetWeightController.text.trim()),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (!mounted) return;

      setState(() {
        _hasProfile = true;
        _isEditing = false;
      });

      _showMessage('Lưu hồ sơ thành công!');
    } catch (e) {
      _showMessage('Không thể lưu hồ sơ: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  // Hủy chỉnh sửa và tải lại dữ liệu đã lưu
  Future<void> _cancelEditing() async {
    if (_isSaving) return;

    if (!_hasProfile) {
      // Hồ sơ mới chưa lưu: không thể hủy để xem dữ liệu
      setState(() {
        _heightController.clear();
        _weightController.clear();
        _targetHeightController.clear();
        _targetWeightController.clear();
        _dateOfBirth = null;
      });

      _showMessage('Bạn cần hoàn thiện hồ sơ lần đầu');
      return;
    }

    setState(() {
      _isLoading = true;
    });

    await _loadProfile();
  }

  // Thông báo
  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  // Ô nhập số
  Widget _buildNumberField({
    required String label,
    required TextEditingController controller,
    required String unit,
    required IconData icon,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextFormField(
        controller: controller,
        readOnly: !_isEditing,
        keyboardType: const TextInputType.numberWithOptions(
          decimal: true,
        ),
        decoration: InputDecoration(
          labelText: label,
          suffixText: unit,
          prefixIcon: Icon(icon),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          filled: !_isEditing,
          fillColor: !_isEditing
              ? Colors.grey.withValues(alpha: 0.08)
              : null,
        ),
        validator: (value) {
          if (!_isEditing) return null;

          if (value == null || value.trim().isEmpty) {
            return 'Vui lòng nhập $label';
          }

          final number = double.tryParse(value.trim());

          if (number == null || number <= 0) {
            return 'Vui lòng nhập số hợp lệ';
          }

          return null;
        },
      ),
    );
  }

  @override
  void dispose() {
    _heightController.dispose();
    _weightController.dispose();
    _targetHeightController.dispose();
    _targetWeightController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currentUser = user;

    if (currentUser == null) {
      return const Scaffold(
        body: Center(
          child: Text('Bạn chưa đăng nhập'),
        ),
      );
    }

    if (_isLoading) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Hồ sơ cá nhân'),
      ),

      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),

        child: Form(
          key: _formKey,

          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,

            children: [
              // Ảnh đại diện
              Center(
                child: CircleAvatar(
                  radius: 55,
                  backgroundImage: currentUser.photoURL != null
                      ? NetworkImage(currentUser.photoURL!)
                      : null,
                  child: currentUser.photoURL == null
                      ? const Icon(Icons.person, size: 55)
                      : null,
                ),
              ),

              const SizedBox(height: 16),

              // Tên Google
              Text(
                currentUser.displayName ??
                    'Người dùng HealthTracker',
                style: const TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),

              const SizedBox(height: 6),

              Text(
                currentUser.email ?? '',
                style: const TextStyle(
                  color: Colors.grey,
                ),
                textAlign: TextAlign.center,
              ),

              const SizedBox(height: 28),

              const Divider(),

              const SizedBox(height: 12),

              // Tiêu đề thông tin
              Text(
                'Thông tin cá nhân',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),

              const SizedBox(height: 18),

              // Ngày sinh
              InkWell(
                onTap: _isEditing ? _selectDate : null,
                borderRadius: BorderRadius.circular(12),

                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: 'Ngày sinh',
                    prefixIcon: const Icon(Icons.cake),
                    suffixIcon: _isEditing
                        ? const Icon(Icons.calendar_month)
                        : null,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    filled: !_isEditing,
                    fillColor: !_isEditing
                        ? Colors.grey.withValues(alpha: 0.08)
                        : null,
                  ),
                  child: Text(_formattedDate),
                ),
              ),

              const SizedBox(height: 12),

              // Tuổi tự động
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.person_outline),
                title: const Text('Tuổi'),
                subtitle: Text(
                  _age == null
                      ? 'Chưa cập nhật'
                      : '$_age tuổi',
                ),
              ),

              const SizedBox(height: 12),

              // Chiều cao
              _buildNumberField(
                label: 'Chiều cao hiện tại',
                controller: _heightController,
                unit: 'cm',
                icon: Icons.height,
              ),

              // Cân nặng
              _buildNumberField(
                label: 'Cân nặng hiện tại',
                controller: _weightController,
                unit: 'kg',
                icon: Icons.monitor_weight,
              ),

              const Divider(height: 32),

              Text(
                'Mục tiêu sức khỏe',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),

              const SizedBox(height: 18),

              // Chiều cao mục tiêu
              _buildNumberField(
                label: 'Chiều cao mục tiêu',
                controller: _targetHeightController,
                unit: 'cm',
                icon: Icons.height,
              ),

              // Cân nặng mục tiêu
              _buildNumberField(
                label: 'Cân nặng mục tiêu',
                controller: _targetWeightController,
                unit: 'kg',
                icon: Icons.flag,
              ),

              const SizedBox(height: 20),

              // Nút chỉnh sửa
              if (!_isEditing)
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      setState(() {
                        _isEditing = true;
                      });
                    },
                    icon: const Icon(Icons.edit),
                    label: const Text('Chỉnh sửa hồ sơ'),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        vertical: 15,
                      ),
                    ),
                  ),
                )

              // Nút lưu và hủy
              else
                Column(
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: _isSaving
                            ? null
                            : _saveProfile,
                        icon: _isSaving
                            ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                          ),
                        )
                            : const Icon(Icons.save),
                        label: Text(
                          _isSaving
                              ? 'Đang lưu...'
                              : 'Lưu thay đổi',
                        ),
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            vertical: 15,
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 10),

                    if (_hasProfile)
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: _isSaving
                              ? null
                              : _cancelEditing,
                          icon: const Icon(Icons.close),
                          label: const Text('Hủy'),
                        ),
                      ),
                  ],
                ),

              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }
}
