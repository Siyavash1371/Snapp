import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SnappExpenseApp());
}

/* ================= ابزارها ================= */

const String _enD = '0123456789';
const String _faD = '۰۱۲۳۴۵۶۷۸۹';
const String _arD = '٠١٢٣٤٥٦٧٨٩';

String fa(String s) {
  var o = s;
  for (var i = 0; i < 10; i++) {
    o = o.replaceAll(_enD[i], _faD[i]);
  }
  return o;
}

String toEn(String s) {
  var o = s;
  for (var i = 0; i < 10; i++) {
    o = o.replaceAll(_faD[i], _enD[i]).replaceAll(_arD[i], _enD[i]);
  }
  return o;
}

String money(int v) => fa(v.toString().replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (m) => '${m[1]},'));

const List<String> kMonths = [
  'فروردین', 'اردیبهشت', 'خرداد', 'تیر', 'مرداد', 'شهریور',
  'مهر', 'آبان', 'آذر', 'دی', 'بهمن', 'اسفند'
];
const List<String> kPayments = ['نقدی', 'کیف پول', 'آنلاین'];
const Map<String, IconData> kCategories = {
  'سفر اسنپ': Icons.directions_car_filled,
  'اسنپ‌فود': Icons.restaurant,
  'اسنپ‌باکس': Icons.local_shipping,
  'اسنپ‌مارکت': Icons.shopping_basket,
  'سایر': Icons.receipt_long,
};

/* ====== تبدیل تاریخ میلادی/شمسی ====== */

const List<int> _gdm = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334];

List<int> g2j(DateTime d) {
  final gy = d.year, gm = d.month, gd = d.day;
  final gy2 = gm > 2 ? gy + 1 : gy;
  var days = 355666 + (365 * gy) + ((gy2 + 3) ~/ 4) - ((gy2 + 99) ~/ 100) +
      ((gy2 + 399) ~/ 400) + gd + _gdm[gm - 1];
  var jy = -1595 + 33 * (days ~/ 12053);
  days %= 12053;
  jy += 4 * (days ~/ 1461);
  days %= 1461;
  if (days > 365) {
    jy += (days - 1) ~/ 365;
    days = (days - 1) % 365;
  }
  int jm, jd;
  if (days < 186) {
    jm = 1 + days ~/ 31;
    jd = 1 + days % 31;
  } else {
    jm = 7 + (days - 186) ~/ 30;
    jd = 1 + (days - 186) % 30;
  }
  return [jy, jm, jd];
}

bool isLeapJalali(int jy) =>
    const [1, 5, 9, 13, 17, 22, 26, 30].contains(jy % 33);

DateTime j2g(int jy, int jm, int jd) {
  final jy2 = jy + 1595;
  var days = -355668 + (365 * jy2) + ((jy2 ~/ 33) * 8) +
      (((jy2 % 33) + 3) ~/ 4) + jd +
      (jm < 7 ? (jm - 1) * 31 : ((jm - 7) * 30) + 186);
  var gy = 400 * (days ~/ 146097);
  days %= 146097;
  if (days > 36524) {
    gy += 100 * ((days - 1) ~/ 36524);
    days %= 36524;
    if (days >= 365) days++;
  }
  gy += 4 * (days ~/ 1461);
  days %= 1461;
  if (days > 365) {
    gy += (days - 1) ~/ 365;
    days = (days - 1) % 365;
  }
  var gd = days + 1;
  final leap = (gy % 4 == 0 && gy % 100 != 0) || (gy % 400 == 0);
  final lens = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
  var gm = 1;
  for (; gm <= 12; gm++) {
    if (gd <= lens[gm - 1]) break;
    gd -= lens[gm - 1];
  }
  return DateTime(gy, gm, gd);
}

int daysInJalaliMonth(int jy, int jm) {
  if (jm <= 6) return 31;
  if (jm <= 11) return 30;
  return isLeapJalali(jy) ? 30 : 29;
}

String jalaliLabel(DateTime d) {
  final j = g2j(d);
  return '${fa('${j[2]}')} ${kMonths[j[1] - 1]} ${fa('${j[0]}')}';
}

/* ================= مدل و ذخیره‌سازی ================= */

class Trip {
  final String id;
  final DateTime date;
  final int amount;
  final String category;
  final String payment;
  final String note;

  Trip({
    required this.id,
    required this.date,
    required this.amount,
    required this.category,
    required this.payment,
    this.note = '',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date.toIso8601String(),
        'amount': amount,
        'category': category,
        'payment': payment,
        'note': note,
      };

  factory Trip.fromJson(Map<String, dynamic> j) => Trip(
        id: j['id'] as String,
        date: DateTime.parse(j['date'] as String),
        amount: j['amount'] as int,
        category: j['category'] as String,
        payment: j['payment'] as String,
        note: (j['note'] ?? '') as String,
      );
}

class Store {
  static const _key = 'snapp_trips_v1';

  static Future<List<Trip>> load() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(_key);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((e) => Trip.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> save(List<Trip> trips) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(
        _key, jsonEncode(trips.map((e) => e.toJson()).toList()));
  }
}

/* ================= فرمت‌کننده مبلغ ================= */

class _PriceFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = toEn(newValue.text).replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) {
      return const TextEditingValue(
          text: '', selection: TextSelection.collapsed(offset: 0));
    }
    final f = money(int.parse(digits));
    return TextEditingValue(
        text: f, selection: TextSelection.collapsed(offset: f.length));
  }
}

/* ================= اپ اصلی ================= */

const Color kGreen = Color(0xFF00B368);
const Color kGreenDark = Color(0xFF00784A);

class SnappExpenseApp extends StatelessWidget {
  const SnappExpenseApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'هزینه‌های اسنپ',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: kGreen),
        scaffoldBackgroundColor: const Color(0xFFF5F6F8),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFFF5F6F8),
          elevation: 0,
          centerTitle: true,
          foregroundColor: Colors.black87,
        ),
      ),
      builder: (ctx, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox(),
      ),
      home: const HomePage(),
    );
  }
}

/* ================= صفحه اصلی ================= */

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final List<Trip> _trips = [];
  bool _loading = true;
  int _year = 0;
  int _month = 0;
  int _budget = 0;

  @override
  void initState() {
    super.initState();
    final now = g2j(DateTime.now());
    _year = now[0];
    _month = now[1];
    _load();
  }

  Future<void> _load() async {
    final trips = await Store.load();
    final sp = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _trips
        ..clear()
        ..addAll(trips);
      _budget = sp.getInt('snapp_budget') ?? 0;
      _loading = false;
    });
  }

  void _shiftMonth(int delta) {
    setState(() {
      _month += delta;
      if (_month > 12) {
        _month = 1;
        _year++;
      } else if (_month < 1) {
        _month = 12;
        _year--;
      }
    });
  }

  List<Trip> get _monthTrips {
    final list = _trips.where((t) {
      final j = g2j(t.date);
      return j[0] == _year && j[1] == _month;
    }).toList();
    list.sort((a, b) => b.date.compareTo(a.date));
    return list;
  }

  Future<void> _openForm([Trip? trip]) async {
    final result = await Navigator.of(context).push<Trip>(
      MaterialPageRoute(builder: (_) => TripFormPage(trip: trip)),
    );
    if (result == null || !mounted) return;
    setState(() {
      final i = _trips.indexWhere((t) => t.id == result.id);
      if (i >= 0) {
        _trips[i] = result;
      } else {
        _trips.add(result);
      }
      final j = g2j(result.date);
      _year = j[0];
      _month = j[1];
    });
    await Store.save(_trips);
  }

  Future<void> _delete(Trip t) async {
    final idx = _trips.indexOf(t);
    setState(() => _trips.remove(t));
    await Store.save(_trips);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: const Text('سفر حذف شد'),
      action: SnackBarAction(
        label: 'بازگرداندن',
        onPressed: () {
          setState(() => _trips.insert(idx.clamp(0, _trips.length), t));
          Store.save(_trips);
        },
      ),
    ));
  }

  Future<void> _editBudget() async {
    final ctrl = TextEditingController(text: _budget > 0 ? money(_budget) : '');
    final v = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('بودجه ماهانه'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          inputFormatters: [_PriceFormatter()],
          decoration: const InputDecoration(
              hintText: 'مثلاً ۲,۰۰۰,۰۰۰', suffixText: 'تومان'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, 0),
              child: const Text('حذف بودجه')),
          FilledButton(
            onPressed: () => Navigator.pop(
                ctx,
                int.tryParse(
                        toEn(ctrl.text).replaceAll(RegExp(r'[^0-9]'), '')) ??
                    0),
            child: const Text('ذخیره'),
          ),
        ],
      ),
    );
    if (v == null) return;
    final sp = await SharedPreferences.getInstance();
    await sp.setInt('snapp_budget', v);
    setState(() => _budget = v);
  }

  @override
  Widget build(BuildContext context) {
    final trips = _monthTrips;
    final total = trips.fold<int>(0, (s, t) => s + t.amount);

    return Scaffold(
      appBar: AppBar(
        title: const Text('هزینه‌های اسنپ',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
        actions: [
          IconButton(
            tooltip: 'بودجه ماهانه',
            onPressed: _editBudget,
            icon: const Icon(Icons.account_balance_wallet_outlined),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        backgroundColor: kGreen,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('ثبت سفر'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.only(bottom: 100),
                children: [
                  _summaryCard(trips, total),
                  if (trips.isEmpty)
                    _empty()
                  else ...[
                    _breakdown(trips, total),
                    const SizedBox(height: 12),
                    ...trips.map(_tile),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _summaryCard(List<Trip> trips, int total) {
    final count = trips.length;
    final avg = count == 0 ? 0 : total ~/ count;
    final remaining = _budget - total;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [kGreen, kGreenDark],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
              color: kGreen.withOpacity(0.28),
              blurRadius: 20,
              offset: const Offset(0, 8)),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                  onPressed: () => _shiftMonth(-1),
                  icon: const Icon(Icons.chevron_right, color: Colors.white)),
              Expanded(
                child: Center(
                  child: Text('${kMonths[_month - 1]} ${fa('$_year')}',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w600)),
                ),
              ),
              IconButton(
                  onPressed: () => _shiftMonth(1),
                  icon: const Icon(Icons.chevron_left, color: Colors.white)),
            ],
          ),
          Text('${money(total)} تومان',
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 28,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 14),
          Row(
            children: [
              _statBox('تعداد سفر', fa('$count')),
              _statBox('میانگین', money(avg)),
              _statBox('بودجه', _budget == 0 ? '—' : money(_budget)),
            ],
          ),
          if (_budget > 0) ...[
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: LinearProgressIndicator(
                value: (total / _budget).clamp(0.0, 1.0),
                minHeight: 8,
                backgroundColor: Colors.white24,
                valueColor: AlwaysStoppedAnimation(
                    total > _budget ? Colors.orangeAccent : Colors.white),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              remaining >= 0
                  ? 'باقی‌مانده بودجه: ${money(remaining)} تومان'
                  : 'بیش از بودجه: ${money(-remaining)} تومان',
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }

  Widget _statBox(String title, String value) {
    return Expanded(
      child: Column(
        children: [
          Text(title,
              style: const TextStyle(color: Colors.white70, fontSize: 11)),
          const SizedBox(height: 4),
          Text(value,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }

  Widget _breakdown(List<Trip> trips, int total) {
    final Map<String, int> map = {};
    for (final t in trips) {
      map[t.category] = (map[t.category] ?? 0) + t.amount;
    }
    final entries = map.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: Colors.white, borderRadius: BorderRadius.circular(20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('تفکیک هزینه‌ها',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          const SizedBox(height: 14),
          for (final e in entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                children: [
                  Row(
                    children: [
                      Icon(kCategories[e.key] ?? Icons.receipt_long,
                          size: 17, color: kGreen),
                      const SizedBox(width: 8),
                      Expanded(
                          child: Text(e.key,
                              style: const TextStyle(fontSize: 13))),
                      Text('${money(e.value)} تومان',
                          style: const TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.w600)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: total == 0 ? 0 : e.value / total,
                      minHeight: 6,
                      backgroundColor: const Color(0xFFEDEFF2),
                      valueColor: const AlwaysStoppedAnimation(kGreen),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _tile(Trip t) {
    return Dismissible(
      key: ValueKey(t.id),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => _delete(t),
      background: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 24),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
            color: Colors.redAccent, borderRadius: BorderRadius.circular(16)),
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(16)),
        child: ListTile(
          onTap: () => _openForm(t),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16)),
          leading: CircleAvatar(
            backgroundColor: const Color(0xFFE8F7F0),
            child: Icon(kCategories[t.category] ?? Icons.receipt_long,
                color: kGreen, size: 20),
          ),
          title: Text(t.category,
              style:
                  const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          subtitle: Text(
            [
              jalaliLabel(t.date),
              t.payment,
              if (t.note.isNotEmpty) t.note,
            ].join(' • '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11.5, color: Colors.black54),
          ),
          trailing: Text('${money(t.amount)}',
              style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                  color: kGreenDark)),
        ),
      ),
    );
  }

  Widget _empty() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 70),
      child: Column(
        children: const [
          Icon(Icons.directions_car_outlined, size: 76, color: Colors.black26),
          SizedBox(height: 14),
          Text('هنوز سفری در این ماه ثبت نشده',
              style: TextStyle(color: Colors.black54)),
          SizedBox(height: 4),
          Text('با دکمه «ثبت سفر» شروع کنید',
              style: TextStyle(color: Colors.black38, fontSize: 12)),
        ],
      ),
    );
  }
}

/* ================= فرم ثبت/ویرایش ================= */

class TripFormPage extends StatefulWidget {
  final Trip? trip;
  const TripFormPage({super.key, this.trip});
  @override
  State<TripFormPage> createState() => _TripFormPageState();
}

class _TripFormPageState extends State<TripFormPage> {
  late final TextEditingController _amountCtrl;
  late final TextEditingController _noteCtrl;
  late String _category;
  late String _payment;
  late DateTime _date;

  @override
  void initState() {
    super.initState();
    final t = widget.trip;
    _amountCtrl = TextEditingController(text: t == null ? '' : money(t.amount));
    _noteCtrl = TextEditingController(text: t?.note ?? '');
    _category = t?.category ?? kCategories.keys.first;
    _payment = t?.payment ?? kPayments.first;
    _date = t?.date ?? DateTime.now();
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _save() {
    final raw = toEn(_amountCtrl.text).replaceAll(RegExp(r'[^0-9]'), '');
    final amount = int.tryParse(raw) ?? 0;
    if (amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('لطفاً مبلغ را وارد کنید')));
      return;
    }
    Navigator.pop(
      context,
      Trip(
        id: widget.trip?.id ??
            DateTime.now().microsecondsSinceEpoch.toString(),
        date: _date,
        amount: amount,
        category: _category,
        payment: _payment,
        note: _noteCtrl.text.trim(),
      ),
    );
  }

  Future<void> _pickDate() async {
    final j = g2j(_date);
    int y = j[0], m = j[1], d = j[2];
    final nowY = g2j(DateTime.now())[0];

    final res = await showDialog<DateTime>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) {
          final maxD = daysInJalaliMonth(y, m);
          if (d > maxD) d = maxD;
          return AlertDialog(
            title: const Text('انتخاب تاریخ'),
            content: Row(
              children: [
                Expanded(
                  child: _dd<int>(
                    label: 'سال',
                    value: y,
                    items: [for (var i = nowY - 5; i <= nowY + 1; i++) i],
                    onChanged: (v) => setSt(() => y = v),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _dd<int>(
                    label: 'ماه',
                    value: m,
                    items: List.generate(12, (i) => i + 1),
                    labelOf: (v) => kMonths[v - 1],
                    onChanged: (v) => setSt(() => m = v),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _dd<int>(
                    label: 'روز',
                    value: d,
                    items: List.generate(maxD, (i) => i + 1),
                    onChanged: (v) => setSt(() => d = v),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('انصراف')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, j2g(y, m, d)),
                  child: const Text('تایید')),
            ],
          );
        },
      ),
    );
    if (res != null) setState(() => _date = res);
  }

  Widget _dd<T>({
    required String label,
    required T value,
    required List<T> items,
    String Function(T)? labelOf,
    required ValueChanged<T> onChanged,
  }) {
    return DropdownButtonFormField<T>(
      value: value,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        border: const OutlineInputBorder(),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      ),
      items: items
          .map((e) => DropdownMenuItem<T>(
                value: e,
                child: Text(labelOf == null ? fa('$e') : labelOf(e),
                    style: const TextStyle(fontSize: 13)),
              ))
          .toList(),
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }

  Widget _title(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 8, top: 4, right: 4),
        child: Text(t,
            style: const TextStyle(
                fontSize: 13,
                color: Colors.black54,
                fontWeight: FontWeight.w600)),
      );

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.trip != null;
    return Scaffold(
      appBar: AppBar(
          title: Text(isEdit ? 'ویرایش سفر' : 'ثبت سفر جدید',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
                color: Colors.white, borderRadius: BorderRadius.circular(20)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('مبلغ (تومان)',
                    style: TextStyle(fontSize: 12, color: Colors.black54)),
                TextField(
                  controller: _amountCtrl,
                  autofocus: !isEdit,
                  keyboardType: TextInputType.number,
                  inputFormatters: [_PriceFormatter()],
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.bold,
                      color: kGreenDark),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    hintText: '۰',
                    hintStyle: TextStyle(color: Colors.black26),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _title('نوع سرویس'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: kCategories.entries
                .map((e) => ChoiceChip(
                      label: Text(e.key,
                          style: const TextStyle(fontSize: 12.5)),
                      avatar: Icon(e.value, size: 17),
                      selected: _category == e.key,
                      selectedColor: const Color(0xFFE8F7F0),
                      onSelected: (_) => setState(() => _category = e.key),
                    ))
                .toList(),
          ),
          const SizedBox(height: 20),
          _title('روش پرداخت'),
          Wrap(
            spacing: 8,
            children: kPayments
                .map((p) => ChoiceChip(
                      label:
                          Text(p, style: const TextStyle(fontSize: 12.5)),
                      selected: _payment == p,
                      selectedColor: const Color(0xFFE8F7F0),
                      onSelected: (_) => setState(() => _payment = p),
                    ))
                .toList(),
          ),
          const SizedBox(height: 20),
          _title('تاریخ'),
          InkWell(
            onTap: _pickDate,
            borderRadius: BorderRadius.circular(16),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16)),
              child: Row(
                children: [
                  const Icon(Icons.calendar_month, color: kGreen, size: 20),
                  const SizedBox(width: 10),
                  const Text('تاریخ سفر', style: TextStyle(fontSize: 13)),
                  const Spacer(),
                  Text(jalaliLabel(_date),
                      style: const TextStyle(
                          fontWeight: FontWeight.w600, fontSize: 13)),
                  const SizedBox(width: 4),
                  const Icon(Icons.chevron_left,
                      size: 18, color: Colors.black38),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          _title('توضیح / مسیر (اختیاری)'),
          TextField(
            controller: _noteCtrl,
            maxLength: 60,
            decoration: InputDecoration(
              hintText: 'مثلاً: ونک → تجریش',
              filled: true,
              fillColor: Colors.white,
              counterText: '',
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none),
            ),
          ),
          const SizedBox(height: 28),
          FilledButton(
            onPressed: _save,
            style: FilledButton.styleFrom(
              backgroundColor: kGreen,
              minimumSize: const Size.fromHeight(54),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
            ),
            child: Text(isEdit ? 'ذخیره تغییرات' : 'ثبت سفر',
                style: const TextStyle(
                    fontSize: 15, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }
}
