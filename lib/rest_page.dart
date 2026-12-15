import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class RestPage extends StatefulWidget {
  const RestPage({super.key});
  @override
  State<RestPage> createState() => _RestPageState();
}

class _RestPageState extends State<RestPage> {
  static const accent = Color(0xFF5266B8);
  int selected = 300, remaining = 300;
  Timer? timer;
  DateTime? deadline;
  bool running = false;
  bool soundEnabled = true;
  bool vibrationEnabled = true;
  Future<void> alertFinished() async {
    if (soundEnabled) {
      try { await SystemSound.play(SystemSoundType.click); } catch (_) {}
    }
    if (vibrationEnabled) {
      try { await HapticFeedback.vibrate(); } catch (_) {}
    }
  }
  final String mode = 'Thư giãn';
  CollectionReference<Map<String, dynamic>>? get records {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    return uid == null ? null : FirebaseFirestore.instance.collection('users').doc(uid).collection('restRecords');
  }
  String clock(int s) => '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
  String date(DateTime d) => '${d.day}/${d.month}/${d.year}';
  String time(DateTime d) => '${d.hour.toString().padLeft(2,'0')}:${d.minute.toString().padLeft(2,'0')}';
  void notice(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }
  Future<void> save(Map<String, dynamic> data) async {
    final ref = records;
    if (ref == null) { notice('Vui lòng đăng nhập để lưu nhật ký.'); return; }
    try { await ref.add({...data, 'createdAt': FieldValue.serverTimestamp()}); notice('Đã lưu nhật ký.'); }
    catch (_) { notice('Không thể lưu. Kiểm tra kết nối và quyền Firebase.'); }
  }
  void start() {
    if (running) return;
    if (remaining == 0) remaining = selected;
    deadline = DateTime.now().add(Duration(seconds: remaining));
    setState(() => running = true);
    timer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      final left = (deadline!.difference(DateTime.now()).inMilliseconds / 1000).ceil();
      if (left <= 0) {
        timer?.cancel();
        setState(() { remaining = 0; running = false; });
        unawaited(alertFinished());
        notice('Đã hoàn thành phiên nghỉ. Bạn có thể nghỉ thêm nếu cần.');
        save({'type':'rest','mode':mode,'seconds':selected,'date':Timestamp.now()});
      } else if (left != remaining) { setState(() => remaining = left); }
    });
  }
  void pause() { timer?.cancel(); setState(() => running = false); }
  void reset() { timer?.cancel(); setState(() { running = false; remaining = selected; }); }
  void choose(int s) { timer?.cancel(); setState(() { running = false; selected = s; remaining = s; }); }
  final player = AudioPlayer();
  final notifications = FlutterLocalNotificationsPlugin();
  Timer? audioTimer;
  String track = 'rain';
  bool playing = false, audioBusy = false, reminderBusy = false;
  bool reminder = false;
  double volume = .35;
  int audioMinutes = 15;
  TimeOfDay bedtime = const TimeOfDay(hour: 22, minute: 30);
  static const reminderId = 8042;
  @override
  void initState() { super.initState(); unawaited(loadReminder()); }
  Future<void> loadReminder() async {
    try {
      tzdata.initializeTimeZones();
      tz.setLocalLocation(tz.getLocation('Asia/Ho_Chi_Minh'));
      await notifications.initialize(const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        bedtime = TimeOfDay(hour: prefs.getInt('recovery_hour') ?? 22, minute: prefs.getInt('recovery_minute') ?? 30);
        reminder = prefs.getBool('recovery_reminder') ?? false;
      });
    } catch (_) { notice('Không thể khởi tạo nhắc nhở.'); }
  }
  Future<void> configureReminder(bool enabled, TimeOfDay value) async {
    if (reminderBusy) return;
    setState(() => reminderBusy = true);
    try {
      if (enabled) {
        final android = notifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
        final granted = await android?.requestNotificationsPermission();
        if (granted == false) { notice('Bạn cần cho phép thông báo Android.'); return; }
        final now = tz.TZDateTime.now(tz.local);
        var next = tz.TZDateTime(tz.local, now.year, now.month, now.day, value.hour, value.minute);
        if (!next.isAfter(now)) next = tz.TZDateTime(tz.local, now.year, now.month, now.day + 1, value.hour, value.minute);
        await notifications.zonedSchedule(reminderId, 'Đến giờ chuẩn bị đi ngủ', 'Dành thời gian thư giãn và chuẩn bị nghỉ ngơi.', next,
            const NotificationDetails(android: AndroidNotificationDetails('bedtime', 'Nhắc giờ ngủ', importance: Importance.defaultImportance)),
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            matchDateTimeComponents: DateTimeComponents.time);
      } else { await notifications.cancel(reminderId); }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('recovery_hour', value.hour);
      await prefs.setInt('recovery_minute', value.minute);
      await prefs.setBool('recovery_reminder', enabled);
      if (mounted) setState(() { bedtime = value; reminder = enabled; });
    } catch (_) { notice('Không thể cập nhật nhắc nhở. Kiểm tra cấu hình Android.'); }
    finally { if (mounted) setState(() => reminderBusy = false); }
  }
  Future<void> toggleAudio() async {
    if (audioBusy) return;
    setState(() => audioBusy = true);
    try {
      if (playing) { await player.pause(); audioTimer?.cancel(); }
      else {
        await player.setReleaseMode(ReleaseMode.loop);
        await player.setVolume(volume);
        await player.play(AssetSource('nature/$track.wav'));
        audioTimer?.cancel();
        audioTimer = Timer(Duration(minutes: audioMinutes), () async {
          await player.stop(); if (mounted) setState(() => playing = false);
        });
      }
      if (mounted) setState(() => playing = !playing);
    } catch (_) { notice('Không thể phát âm thanh. Kiểm tra assets.'); }
    finally { if (mounted) setState(() => audioBusy = false); }
  }
  Widget naturePanel() => panel(Column(children: [
    DropdownButton<String>(isExpanded: true, value: track, items: const [
      DropdownMenuItem(value:'rain',child:Text('Tiếng mưa')),
      DropdownMenuItem(value:'waves',child:Text('Sóng biển')),
      DropdownMenuItem(value:'forest',child:Text('Gió trong rừng')),
      DropdownMenuItem(value:'stream',child:Text('Suối chảy')),
    ], onChanged: playing || audioBusy ? null : (v) => setState(() => track = v!)),
    Row(children:[const Icon(Icons.volume_down), Expanded(child:Slider(value:volume,onChanged:(v){setState(()=>volume=v); unawaited(player.setVolume(v));})),const Icon(Icons.volume_up)]),
    DropdownButton<int>(value:audioMinutes,items:[5,15,30,60].map((v)=>DropdownMenuItem(value:v,child:Text('Tự tắt sau $v phút'))).toList(),onChanged:playing || audioBusy?null:(v)=>setState(()=>audioMinutes=v!)),
    FilledButton.icon(onPressed:audioBusy?null:toggleAudio,icon:Icon(playing?Icons.pause:Icons.play_arrow),label:Text(playing?'Tạm dừng':'Phát âm thanh')),
  ]));
  Widget bedtimePanel() => panel(Column(children:[
    ListTile(leading:const Icon(Icons.bedtime_outlined),title:const Text('Giờ nhắc đi ngủ'),subtitle:Text(bedtime.format(context)),onTap:reminderBusy?null:() async {final v=await showTimePicker(context:context,initialTime:bedtime);if(v!=null && mounted) await configureReminder(reminder,v);}),
    SwitchListTile(title:const Text('Nhắc mỗi ngày'),value:reminder,onChanged:reminderBusy?null: (v)=>configureReminder(v,bedtime)),
    const Text('Thông báo có thể đến muộn do chế độ tiết kiệm pin.'),
  ]));
  @override
  void dispose() { timer?.cancel(); audioTimer?.cancel(); unawaited(player.dispose()); super.dispose(); }
  Future<void> custom() async {
    String minutes = '';
    final result = await showDialog<int>(context: context, builder: (ctx) => AlertDialog(title: const Text('Thời gian tùy chỉnh'), content: TextField(onChanged: (value) => minutes = value, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText:'Số phút (1–120)')), actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Hủy')), TextButton(onPressed:(){final n=int.tryParse(minutes); if(n!=null && n>=1 && n<=120) Navigator.pop(ctx,n);},child:const Text('Áp dụng'))]));
    if (mounted && result != null) choose(result * 60);
  }
  Future<DateTime?> pickMoment(DateTime initial) async {
    final d = await showDatePicker(context:context, initialDate:initial, firstDate:DateTime.now().subtract(const Duration(days:365)), lastDate:DateTime.now());
    if(d==null || !mounted) return null;
    final t=await showTimePicker(context:context,initialTime:TimeOfDay.fromDateTime(initial));
    return t==null?null:DateTime(d.year,d.month,d.day,t.hour,t.minute);
  }
  Future<void> sleepEntry() async {
    DateTime end=DateTime.now(), begin=end.subtract(const Duration(hours:8));
    String quality='Bình thường';
    String note = '';
    final result=await showDialog<Map<String,dynamic>>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,update)=>AlertDialog(title:const Text('Nhật ký giấc ngủ'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      ListTile(title:const Text('Giờ đi ngủ'),subtitle:Text('${date(begin)} • ${time(begin)}'),onTap:() async {final v=await pickMoment(begin);if(v!=null && ctx.mounted) update(()=>begin=v);}),
      ListTile(title:const Text('Giờ thức dậy'),subtitle:Text('${date(end)} • ${time(end)}'),onTap:() async {final v=await pickMoment(end);if(v!=null && ctx.mounted) update(()=>end=v);}),
      DropdownButton<String>(isExpanded:true,value:quality,items:['Khó ngủ','Bình thường','Ngủ ngon'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>update(()=>quality=v!)),
      TextField(onChanged: (value) => note = value,decoration:const InputDecoration(labelText:'Ghi chú (không bắt buộc)')),
      if(!end.isAfter(begin)||end.isAfter(DateTime.now())||end.difference(begin).inHours>=24) const Text('Kiểm tra lại thời gian ngủ và thức dậy.'),
    ])),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Hủy')),FilledButton(onPressed:!end.isAfter(begin)||end.isAfter(DateTime.now())||end.difference(begin).inHours>=24?null:()=>Navigator.pop(ctx,{'type':'sleep','date':Timestamp.fromDate(end),'start':Timestamp.fromDate(begin),'seconds':end.difference(begin).inSeconds,'quality':quality,'note':note.trim()}),child:const Text('Lưu'))])));
    if(result!=null && mounted) await save(result);
  }
  Future<void> moodEntry({DocumentSnapshot<Map<String, dynamic>>? entry}) async {
    final old = entry?.data();
    String mood = old?['mode']?.toString() ?? 'Bình thường';
    String note = old?['note']?.toString() ?? '';
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, update) => AlertDialog(
        title: Text(entry == null ? 'Nhật ký tâm trạng' : 'Sửa nhật ký tâm trạng'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Wrap(spacing: 8, children: ['Vui vẻ', 'Bình thường', 'Mệt mỏi', 'Căng thẳng'].map((v) => ChoiceChip(label: Text(v), selected: mood == v, onSelected: (_) => update(() => mood = v))).toList()),
          TextFormField(initialValue: note, onChanged: (v) => note = v, maxLines: 3, decoration: const InputDecoration(labelText: 'Ghi chú tùy chọn')),
        ])),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Hủy')),
          FilledButton(onPressed: () { FocusScope.of(ctx).unfocus(); Navigator.pop(ctx, {'type': 'mood', 'mode': mood, 'note': note.trim()}); }, child: const Text('Lưu'))],
      )),
    );
    if (!mounted || result == null) return;
    if (entry == null) {
      await save({...result, 'date': Timestamp.now()});
    } else {
      try { await entry.reference.update({...result, 'updatedAt': FieldValue.serverTimestamp()}); notice('Đã cập nhật nhật ký.'); }
      catch (_) { notice('Không thể cập nhật nhật ký.'); }
    }
  }

  Widget moodHistory(List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) {
    final moods = docs.where((e) => e.data()['type'] == 'mood').toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      heading('Lịch sử nhật ký tâm trạng'),
      if (moods.isEmpty) panel(const Text('Chưa có nhật ký tâm trạng.')),
      ...moods.map((entry) {
        final m = entry.data();
        final t = m['date'];
        final note = (m['note'] ?? '').toString();
        return Card(child: ListTile(
          leading: const Icon(Icons.mood, color: accent),
          title: Text((m['mode'] ?? 'Tâm trạng').toString()),
          subtitle: Text([if (t is Timestamp) '${date(t.toDate())} • ${time(t.toDate())}', note.isEmpty ? 'Không có ghi chú' : note].join('\n')),
          trailing: PopupMenuButton<String>(
            onSelected: (value) async {
              if (value == 'edit') { await moodEntry(entry: entry); return; }
              final yes = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(title: const Text('Xóa nhật ký tâm trạng?'), actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')), TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Xóa'))]));
              if (yes == true && mounted) {
                try { await entry.reference.delete(); notice('Đã xóa nhật ký.'); }
                catch (_) { notice('Không thể xóa nhật ký.'); }
              }
            },
            itemBuilder: (_) => const [PopupMenuItem(value: 'edit', child: Text('Sửa')), PopupMenuItem(value: 'delete', child: Text('Xóa'))],
          ),
        ));
      }),
    ]);
  }
  Widget sleepSummary(List<QueryDocumentSnapshot<Map<String,dynamic>>> docs) {
    final sleeps = docs.where((e) => e.data()['type'] == 'sleep');
    if (sleeps.isEmpty) return panel(const Text('Chưa có dữ liệu giấc ngủ.'));
    final m = sleeps.first.data();
    final start = m['start']; final end = m['date'];
    final seconds = (m['seconds'] as num?)?.toInt() ?? 0;
    return panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Giấc ngủ gần nhất'),
      Text('${seconds ~/ 3600} giờ ${(seconds % 3600) ~/ 60} phút', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
      Text('Chất lượng: ${m['quality'] ?? "Chưa ghi nhận"}'),
      const Divider(),
      Row(children: [Expanded(child: ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.bedtime_outlined), title: const Text('Đi ngủ'), subtitle: Text(start is Timestamp ? time(start.toDate()) : '—'))), Expanded(child: ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.wb_sunny_outlined), title: const Text('Thức dậy'), subtitle: Text(end is Timestamp ? time(end.toDate()) : '—')))])
    ]));
  }
  Widget panel(Widget child) => Card(elevation:0,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(22),side:BorderSide(color:Theme.of(context).dividerColor)),child:Padding(padding:const EdgeInsets.all(16),child:child));
  Widget heading(String s)=>Padding(padding:const EdgeInsets.only(top:20,bottom:8),child:Text(s,style:const TextStyle(fontSize:20,fontWeight:FontWeight.bold)));
  Widget history(List<QueryDocumentSnapshot<Map<String,dynamic>>> docs) {
    final now=DateTime.now();
    final days=List.generate(7,(i)=>DateTime(now.year,now.month,now.day-6+i));
    final totals=days.map((d)=>docs.where((e){final t=e.data()['date'];return e.data()['type']=='sleep' && t is Timestamp && date(t.toDate())==date(d);}).fold<int>(0,(s,e)=>s+((e.data()['seconds'] as num?)?.toInt()??0))).toList();
    final max=totals.fold<int>(1,(a,b)=>a>b?a:b);
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[heading('Giấc ngủ 7 ngày'),panel(Row(crossAxisAlignment:CrossAxisAlignment.end,children:List.generate(7,(i)=>Expanded(child:Column(children:[Text(totals[i]==0?'—':'${(totals[i]/3600).toStringAsFixed(1)}h',style:const TextStyle(fontSize:10)),const SizedBox(height:5),Container(height:100,alignment:Alignment.bottomCenter,child:Container(width:18,height:totals[i]==0?2:100*totals[i]/max,decoration:BoxDecoration(color:accent,borderRadius:BorderRadius.circular(6)))),Text('${days[i].day}/${days[i].month}',style:const TextStyle(fontSize:10))]))))),heading('Lịch sử nghỉ ngơi'),if(docs.isEmpty) const Text('Chưa có nhật ký. Hãy thêm một phiên nghỉ hoặc giấc ngủ.'),...docs.take(30).map((e){final m=e.data();final t=m['date'];final sleep=m['type']=='sleep';final mood=m['type']=='mood';final s=(m['seconds'] as num?)?.toInt()??0;return Card(child:ListTile(leading:Icon(sleep?Icons.bedtime_outlined:mood?Icons.mood:Icons.timer_outlined,color:accent),title:Text(sleep?'Giấc ngủ • ${m['quality']??''}':'${mood?'Tâm trạng • ':''}${m['mode']??'Nghỉ ngơi'}'),subtitle:Text('${t is Timestamp?date(t.toDate()):''}${mood?'':' • ${s~/3600}h ${(s%3600)~/60}p ${s%60}s'}${(m['note']??'').toString().isEmpty?'':'\n${m['note']}'}'),trailing:IconButton(icon:const Icon(Icons.delete_outline),tooltip:'Xóa nhật ký',onPressed:() async {final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Xóa nhật ký?'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Hủy')),TextButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Xóa'))]));if(yes==true){try{await e.reference.delete();notice('Đã xóa.');}catch(_){notice('Không thể xóa nhật ký.');}}})));})]);
  }
  @override
  Widget build(BuildContext context) {
    final ref=records;
    return SingleChildScrollView(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Container(padding:const EdgeInsets.all(24),decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFF35447E),Color(0xFF8079C9)]),borderRadius:BorderRadius.circular(24)),child:const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Icon(Icons.nights_stay_outlined,color:Colors.white,size:36),SizedBox(height:12),Text('Recovery Center',style:TextStyle(color:Colors.white,fontSize:24,fontWeight:FontWeight.bold)),SizedBox(height:8),Text('Dành thời gian chăm sóc bản thân mỗi ngày.',style:TextStyle(color:Colors.white70))])),
      heading('Đồng hồ thư giãn'),panel(Column(children:[const Text('Thả lỏng, hít thở tự nhiên và nghỉ theo nhu cầu.'),const SizedBox(height:12),Wrap(spacing:8,children:[...([60,180,300,600,900].map((s)=>ChoiceChip(label:Text(s<60?'${s}s':s%60==0?'${s~/60} phút':'${s}s'),selected:selected==s,onSelected:running?null:(_)=>choose(s)))),ActionChip(label:const Text('Tùy chỉnh'),onPressed:running?null:custom)]),const SizedBox(height:24),SizedBox(width:180,height:180,child:Stack(alignment:Alignment.center,children:[SizedBox.expand(child:CircularProgressIndicator(value:remaining/selected,strokeWidth:10,color:accent,backgroundColor:accent.withOpacity(.12))),Column(mainAxisSize:MainAxisSize.min,children:[Text(clock(remaining),style:const TextStyle(fontSize:42,fontWeight:FontWeight.bold)),Text(remaining==0?'Hoàn thành':running?'Đang nghỉ':'Sẵn sàng')])])),const SizedBox(height:24),Row(children:[Expanded(child:FilledButton.icon(onPressed:running?pause:start,icon:Icon(running?Icons.pause:Icons.play_arrow),label:Text(running?'Tạm dừng':remaining==selected||remaining==0?'Bắt đầu':'Tiếp tục'))),const SizedBox(width:8),OutlinedButton.icon(onPressed:reset,icon:const Icon(Icons.refresh),label:const Text('Đặt lại'))])])),
      heading('Thông báo hết giờ'),panel(Column(children:[
        SwitchListTile(contentPadding:EdgeInsets.zero,secondary:const Icon(Icons.volume_up),title:const Text('Âm thanh'),value:soundEnabled,onChanged:(v)=>setState(()=>soundEnabled=v)),
        SwitchListTile(contentPadding:EdgeInsets.zero,secondary:const Icon(Icons.vibration),title:const Text('Rung'),value:vibrationEnabled,onChanged:(v)=>setState(()=>vibrationEnabled=v)),
        OutlinedButton.icon(onPressed: soundEnabled || vibrationEnabled ? alertFinished : null,icon:const Icon(Icons.notifications_active_outlined),label:const Text('Thử thông báo')),
      ])),
      heading('Âm thanh thiên nhiên'),naturePanel(),
      heading('Nhắc nhở giờ đi ngủ'),bedtimePanel(),
      heading('Nhật ký giấc ngủ'),panel(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[const Text('Ghi lại giờ ngủ, giờ thức dậy và cảm nhận sau khi ngủ.'),const SizedBox(height:12),FilledButton.icon(onPressed:sleepEntry,icon:const Icon(Icons.add),label:const Text('Thêm giấc ngủ'))])),
      if(ref==null) const Padding(padding:EdgeInsets.all(12),child:Text('Đăng nhập để xem và lưu lịch sử.')) else StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(stream:ref.orderBy('date',descending:true).snapshots(),builder:(context,snapshot){if(snapshot.hasError)return const Text('Không thể tải nhật ký. Kiểm tra kết nối và quyền Firestore.');if(!snapshot.hasData)return const Center(child:CircularProgressIndicator());return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [sleepSummary(snapshot.data!.docs), history(snapshot.data!.docs.where((e) => e.data()['type'] != 'mood').toList())]);}),
      heading('Nhật ký tâm trạng'),panel(ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.mood, color: accent), title: const Text('Bạn cảm thấy thế nào hôm nay?'), trailing: const Icon(Icons.chevron_right), onTap: () => moodEntry())),
      if (ref != null) StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: ref.orderBy('date', descending: true).snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) return const Text('Không thể tải nhật ký tâm trạng.');
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          return moodHistory(snapshot.data!.docs);
        },
      ),
      heading('Gợi ý phục hồi'),panel(const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[ListTile(leading:Icon(Icons.bedtime_outlined),title:Text('Giữ giờ ngủ đều đặn')),ListTile(leading:Icon(Icons.phone_android),title:Text('Giảm màn hình trước khi ngủ')),ListTile(leading:Icon(Icons.spa_outlined),title:Text('Thư giãn và nghỉ thêm khi cơ thể cần'))])),
    ]));
  }
}
