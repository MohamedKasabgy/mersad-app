import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import 'state.dart';
import 'rider_scene.dart';
import 'profile_photo.dart';
import 'live_map.dart';
import 'ui.dart' show toast;

/// Refreshes replace the active trip record; a selection can still hold its
/// initial snapshot. Prefer the current measurement for that same trip.
DeliveryTrip? displayedRiderTrip(AppState state) {
  final selected = state.selectedTrip, active = state.activeTrip;
  if (active != null && (selected == null || selected.id == active.id)) {
    return active;
  }
  return selected ?? (state.trips.isEmpty ? null : state.trips.first);
}

class RiderPage extends StatefulWidget {
  const RiderPage({super.key, required this.state, required this.screen});
  final AppState state;
  final String screen;
  @override
  State<RiderPage> createState() => _RiderPageState();
}

class _RiderPageState extends State<RiderPage> {
  AppState get s => widget.state;
  Timer? tick;
  bool busy = false;
  String? avatarDraft;
  late final TextEditingController name, phone, email;
  void go(String page) => context.go('/rider/$page');
  @override
  void initState() {
    super.initState();
    avatarDraft = s.avatarBase64;
    name = TextEditingController(text: s.riderName);
    phone = TextEditingController(
      text: s.previewMode ? '+966 5XXXXXXXX' : s.phone,
    );
    email = TextEditingController(text: s.email);
    tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted &&
          (s.activeTrip != null ||
              widget.screen == 'my-device' ||
              widget.screen == 'trip-in-progress')) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    tick?.cancel();
    name.dispose();
    phone.dispose();
    email.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) toast(context, readableError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  DeliveryTrip? get trip => displayedRiderTrip(s);
  String get riderId => s.publicRiderId ?? '—';
  String fmtDate(dynamic raw) {
    final d = DateTime.tryParse(raw?.toString() ?? '')?.toLocal();
    if (d == null) return '—';
    final hour = d.hour % 12 == 0 ? 12 : d.hour % 12;
    return '${const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][d.weekday - 1]}, ${d.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1]} ${d.year} · ${hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
  }

  Duration? tripDuration(DeliveryTrip? t) {
    if (t == null) return null;
    final j = t.toJson();
    final start =
        DateTime.tryParse(j['started_at']?.toString() ?? '') ??
        (s.activeTrip?.id == t.id ? s.tripStarted : null);
    final end =
        DateTime.tryParse(j['completed_at']?.toString() ?? '') ??
        (s.activeTrip?.id == t.id ? DateTime.now() : null);
    return start == null || end == null ? null : end.difference(start);
  }

  String duration(Duration? d, {bool hours = false}) {
    if (d == null) return '—';
    if (hours) return '${d.inHours}h ${d.inMinutes % 60}m';
    return '${d.inHours.toString().padLeft(2, '0')}:${(d.inMinutes % 60).toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
  }

  List<SceneAction> navigation({bool dashboard = false}) {
    final pages = dashboard
        ? ['home', 'dashboard', 'my-trips', 'my-device', 'profile']
        : ['home', 'my-trips', 'my-device', 'profile'];
    final labels = dashboard
        ? ['Home', 'Dashboard', 'Trips', 'Device', 'Profile']
        : ['Home', 'Trips', 'Device', 'Profile'];
    return [
      for (var i = 0; i < pages.length; i++)
        SceneAction(
          labels[i],
          Rect.fromLTWH(i * 390 / pages.length, 760, 390 / pages.length, 84),
          () => go(pages[i]),
        ),
    ];
  }

  SceneAction action(
    String label,
    double x,
    double y,
    double w,
    double h,
    VoidCallback callback,
  ) => SceneAction(label, Rect.fromLTWH(x, y, w, h), busy ? null : callback);
  SceneAction back() => action(
    'Back',
    18,
    54,
    48,
    48,
    () => go(
      const {
            'edit-profile': 'profile',
            'my-companies': 'profile',
            'route': 'trip-details',
            'trip-summary': 'my-trips',
          }[widget.screen] ??
          'home',
    ),
  );
  Widget? avatar(Rect rect, String? raw) {
    if (s.previewMode || raw == null) return null;
    try {
      return Positioned.fromRect(
        rect: rect,
        child: ClipOval(
          child: Image.memory(
            base64Decode(raw),
            fit: BoxFit.cover,
            gaplessPlayback: true,
          ),
        ),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> choosePhoto() async {
    if (s.previewMode) return;
    final owner = s.userId, token = s.token;
    final selected = await ProfilePhoto.choose();
    if (mounted && owner == s.userId && token == s.token && selected != null) {
      setState(() => avatarDraft = selected);
    }
  }

  Future<void> openTrip(DeliveryTrip t) async {
    await s.loadTrip(t);
    if (mounted) {
      go(
        t.complete
            ? 'trip-summary'
            : s.demoMode && t.status == 'active'
            ? 'trip-in-progress'
            : 'trip-details',
      );
    }
  }

  Future<void> start() async {
    final t = trip;
    if (t == null) throw StateError('No assigned trip is available');
    await s.startTrip(t);
    await s.connectTelemetry();
    if (mounted) go('trip-in-progress');
  }

  Future<void> finish() async {
    await s.finishTrip();
    if (s.selectedTrip != null) await s.loadTrip(s.selectedTrip!);
    if (mounted) go('trip-summary');
  }

  Future<void> unlink() async {
    await s.gateway.disconnect();
    s.disconnectDevice();
    s.pairedDeviceId = null;
    await s.save();
  }

  Widget liveMap(Rect rect, {bool planned = false}) => Positioned.fromRect(
    rect: rect,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: map(rect.height, planned: planned),
    ),
  );
  Widget map(double height, {bool planned = false}) {
    final points = <LatLng>[];
    for (final raw in s.tripDetail['samples'] as List? ?? []) {
      final p = raw as Map;
      if (p['fix_ok'] == 1 && p['latitude'] is num && p['longitude'] is num) {
        points.add(
          LatLng(
            (p['latitude'] as num).toDouble(),
            (p['longitude'] as num).toDouble(),
          ),
        );
      }
    }
    if (planned) {
      dynamic raw =
          (s.tripDetail['trip'] as Map?)?['planned_route'] ??
          trip?.toJson()['planned_route'];
      if (raw is String) {
        try {
          raw = jsonDecode(raw);
        } catch (_) {
          raw = null;
        }
      }
      if (raw is List) {
        for (final p in raw) {
          if (p is! List || p.length < 2 || p[0] is! num || p[1] is! num) {
            continue;
          }
          final lat = (p[0] as num).toDouble(), lon = (p[1] as num).toDouble();
          if (lat.isFinite &&
              lon.isFinite &&
              lat.abs() <= 90 &&
              lon.abs() <= 180) {
            points.add(LatLng(lat, lon));
          }
        }
      }
    }
    return LiveMap(
      height: height,
      followLocation: widget.screen == 'trip-in-progress',
      latitude: s.gpsFixed
          ? (s.position?['latitude'] as num?)?.toDouble()
          : null,
      longitude: s.gpsFixed
          ? (s.position?['longitude'] as num?)?.toDouble()
          : null,
      points: points,
    );
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: widget.screen == 'home'
        ? SystemUiOverlayStyle.light
        : SystemUiOverlayStyle.dark,
    child: AnimatedBuilder(
      animation: s,
      builder: (context, _) => Scaffold(
        backgroundColor: const Color(0xFFF6F4FB),
        resizeToAvoidBottomInset: true,
        body: screen(),
      ),
    ),
  );
  Widget screen() => switch (widget.screen) {
    'home' => home(),
    'my-device' => device(),
    'profile' => profile(),
    'edit-profile' => editProfile(),
    'my-companies' => companies(),
    'my-trips' => trips(),
    'trip-details' => details(),
    'route' => route(),
    'trip-in-progress' => progress(),
    'trip-summary' => summary(),
    'dashboard' => dashboard(),
    _ => home(),
  };
  Duration workedBetween(DateTime from, DateTime until) {
    var total = Duration.zero;
    final all = [
      ...s.trips,
      if (s.activeTrip != null && !s.trips.any((t) => t.id == s.activeTrip!.id))
        s.activeTrip!,
    ];
    for (final t in all) {
      final j = t.toJson();
      var start =
          DateTime.tryParse(j['started_at']?.toString() ?? '')?.toLocal() ??
          (s.activeTrip?.id == t.id ? s.tripStarted?.toLocal() : null);
      var end =
          DateTime.tryParse(j['completed_at']?.toString() ?? '')?.toLocal() ??
          (s.activeTrip?.id == t.id ? DateTime.now() : null);
      if (start == null || end == null) continue;
      if (start.isBefore(from)) start = from;
      if (end.isAfter(until)) end = until;
      if (end.isAfter(start)) total += end.difference(start);
    }
    return total;
  }

  Widget home() {
    final pending = s.trips
        .where((t) => !t.complete && t.status != 'active')
        .toList();
    final values = <String, String?>{};
    final hidden = <String>{};
    final hiddenElements = <String>{};
    final actions = <SceneAction>[
      ...navigation(),
      action(
        'Notifications',
        318,
        58,
        48,
        48,
        () => toast(
          context,
          s.events.isEmpty
              ? 'No notifications'
              : '${s.events.length} recorded events',
        ),
      ),
      action('See All', 312, 478, 64, 44, () => go('my-trips')),
    ];
    if (!s.previewMode) {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final worked = workedBetween(today, now);
      final completedToday = s.trips.where((t) {
        final at = tripTime(t);
        return t.complete && at != null && !at.isBefore(today);
      }).length;
      values.addAll({
        'Good morning': DateTime.now().hour < 12
            ? 'Good morning'
            : 'Good afternoon',
        'Ahmed': s.riderName.split(' ').first,
        'Ahmed Al-Harbi': s.riderName,
        'AH': s.avatarBase64 == null ? initials(s.riderName) : null,
        'Delivery Rider · MC-0412': s.companyRecords.isEmpty
            ? 'Delivery Rider'
            : 'Delivery Rider · ${s.companyRecords.first['code']}',
        'Verified': 'Pending',
        'RD-20418': riderId,
        '3': '$completedToday',
        '5h 40m': duration(worked, hours: true),
        '2': '${s.events.length}',
        '(3)': '(${pending.length})',
      });
      for (var i = 0; i < 3; i++) {
        final layer = ['Trip HungerStation', 'Trip Jahez', 'Trip Keeta'][i];
        if (i >= pending.length) {
          hidden.add(layer);
          continue;
        }
        final t = pending[i];
        values[['HungerStation', 'Jahez', 'Keeta'][i]] = t.company;
        values[[
              'Al-Rawdah → Al-Hamra',
              'Al-Balad → Al-Safa',
              'Al-Naseem → Al-Rawdah',
            ][i]] =
            '${t.pickup} → ${t.destination}';
        values[['H_2', 'J_2', 'K_2'][i]] = initials(t.company).substring(0, 1);
      }
      for (var i = 0; i < 3; i++) {
        values[['H', 'J', 'K'][i]] = i < s.companyRecords.length
            ? initials(s.companyRecords[i]['name']).substring(0, 1)
            : null;
      }
    }
    for (var i = 0; i < (s.previewMode ? 3 : pending.length.clamp(0, 3)); i++) {
      final t = s.previewMode ? s.trips[i] : pending[i];
      actions.add(
        action(
          t.company,
          22,
          530 + i * 76,
          346,
          68,
          () => run(() => openTrip(t)),
        ),
      );
    }
    if (!s.previewMode) {
      hiddenElements.add('Vector_44');
      hiddenElements.add('Vector_56');
      if (s.events.isEmpty) hiddenElements.add('Vector_35');
      for (var i = s.companyRecords.length; i < 3; i++) {
        hiddenElements.add(['Vector_48', 'Vector_49', 'Vector_50'][i]);
      }
    }
    return RiderScene(
      scene: 'home',
      overlays: s.previewMode
          ? const []
          : [
              ?avatar(const Rect.fromLTWH(43, 177, 54, 54), s.avatarBase64),
              Positioned(
                left: 155,
                top: 442,
                width:
                    80 *
                    (workedBetween(
                              DateTime(
                                DateTime.now().year,
                                DateTime.now().month,
                                DateTime.now().day,
                              ),
                              DateTime.now(),
                            ).inSeconds /
                            (8 * 3600))
                        .clamp(0.0, 1.0),
                height: 5,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xFF6D2BD9),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            ],
      hiddenElements: hiddenElements,
      textWidths: const {
        'Ahmed Al-Harbi': 234,
        'Delivery Rider · MC-0412': 234,
        'RD-20418': 120,
        'Ahmed': 292,
      },
      textColors: s.previewMode
          ? const {}
          : const {'Verified': Color(0xFFD9CCF7)},
      values: values,
      hiddenLayers: hidden,
      actions: actions,
    );
  }

  Widget device() {
    final connected =
        s.previewMode ||
        (s.gateway.supported
            ? s.gateway.bleConnected &&
                  s.telemetryAvailable &&
                  s.transport == 'ble'
            : s.telemetryAvailable && s.transport == 'usb');
    final imu =
        connected &&
        s.telemetryAvailable &&
        s.deviceStatus?['imu_connected'] == true;
    final values = <String, String?>{};
    if (!s.previewMode) {
      values.addAll({
        'MAC: DC:A6:32:9F:B1:4C': s.pairedDeviceId == null
            ? 'ID: —'
            : 'ID: ${s.pairedDeviceId}',
        'Connected': connected ? 'Connected' : 'Disconnected',
        'Active': imu ? 'Active' : 'Unavailable',
        'Real-time': s.queuedSamples > 0
            ? '${s.queuedSamples} queued'
            : s.serverAvailable
            ? 'Real-time'
            : 'Offline',
        '84%': '—',
      });
    }
    return RiderScene(
      scene: 'my-device',
      textWidths: const {'MAC: DC:A6:32:9F:B1:4C': 168},
      textColors: s.previewMode
          ? const {}
          : {
              'Connected': connected
                  ? const Color(0xFF15904D)
                  : const Color(0xFF9A94AE),
              'Connected_2': connected
                  ? const Color(0xFF15904D)
                  : const Color(0xFF9A94AE),
              'Active': imu ? const Color(0xFF15904D) : const Color(0xFF9A94AE),
              'Real-time': s.serverAvailable
                  ? const Color(0xFF6D2BD9)
                  : const Color(0xFF9A94AE),
            },
      paintOverrides: s.previewMode
          ? const {}
          : {
              'Vector_22': connected
                  ? const Color(0xFFDDF3E6)
                  : const Color(0xFFECE8F6),
              'Vector_25': connected
                  ? const Color(0xFF15904D)
                  : const Color(0xFF9A94AE),
              'Vector_27': imu
                  ? const Color(0xFF15904D)
                  : const Color(0xFF9A94AE),
              'Vector_29': s.serverAvailable
                  ? const Color(0xFF6D2BD9)
                  : const Color(0xFF9A94AE),
              'Vector_31': const Color(0xFFECE8F6),
            },
      values: values,
      hiddenElements: s.previewMode ? {} : {'Vector_32'},
      actions: [
        back(),
        ...navigation(),
        action('Device Settings', 22, 608, 346, 52, () => go('connect-device')),
        action('Unlink Device', 22, 672, 346, 54, () => run(unlink)),
      ],
    );
  }

  Widget profile() {
    final values = <String, String?>{};
    if (!s.previewMode) {
      values.addAll({
        'AH': s.avatarBase64 == null ? initials(s.riderName) : null,
        'Ahmed Al-Harbi': s.riderName,
        'Rider ID: RD-20418': 'Rider ID: $riderId',
        '3': '${s.companyRecords.length}',
      });
    }
    return RiderScene(
      scene: 'profile',
      overlays: [?avatar(const Rect.fromLTWH(35, 167, 54, 54), s.avatarBase64)],
      textWidths: const {'Ahmed Al-Harbi': 208, 'Rider ID: RD-20418': 208},
      values: values,
      actions: [
        back(),
        ...navigation(),
        action('Edit Profile', 318, 164, 44, 60, () => go('edit-profile')),
        action('My Companies', 22, 250, 346, 56, () => go('my-companies')),
        action(
          'Account Information',
          22,
          306,
          346,
          56,
          () => go('edit-profile'),
        ),
        action(
          'Change Password',
          22,
          362,
          346,
          56,
          () => go('forgot-password'),
        ),
        action(
          'Notifications',
          22,
          418,
          346,
          56,
          () => run(() async {
            if (s.previewMode) return;
            if (!s.gateway.supported || !await Geolocator.openAppSettings()) {
              throw StateError(
                'Open MERSAD notification settings on your phone.',
              );
            }
          }),
        ),
        action(
          'About MERSAD',
          22,
          474,
          346,
          56,
          () => toast(context, 'MERSAD · Rider Safety & Behavior Monitoring'),
        ),
        action(
          'Logout',
          22,
          552,
          346,
          54,
          () => run(() async {
            await s.logout();
            if (mounted) go('login');
          }),
        ),
      ],
    );
  }

  Widget field(
    TextEditingController c,
    String label,
    double top, {
    TextInputType? keyboard,
  }) => Positioned(
    left: 78,
    top: top,
    width: 270,
    height: 26,
    child: Semantics(
      label: label,
      textField: true,
      child: TextField(
        controller: c,
        keyboardType: keyboard,
        style: const TextStyle(
          fontFamily: 'Inter',
          letterSpacing: 0,
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: Color(0xFF1F1A33),
          height: 1,
        ),
        decoration: InputDecoration(
          isDense: true,
          filled: false,
          border: InputBorder.none,
          focusedBorder: InputBorder.none,
          enabledBorder: InputBorder.none,
          contentPadding: EdgeInsets.zero,
        ),
        textInputAction: TextInputAction.next,
      ),
    ),
  );
  Widget editProfile() => RiderScene(
    scene: 'edit-profile',
    values: {
      'AH': s.previewMode
          ? 'AH'
          : avatarDraft == null
          ? initials(s.riderName)
          : null,
      'Ahmed Al-Harbi': null,
      '+966 5XXXXXXXX': null,
      'ahmed@example.com': null,
      'R-20418': s.previewMode ? 'R-20418' : riderId,
    },
    overlays: [
      if (avatar(const Rect.fromLTWH(155, 118, 80, 80), avatarDraft)
          case final photo?) ...[
        photo,
        Positioned(
          left: 210.8,
          top: 176.2,
          width: 26,
          height: 26,
          child: SvgPicture.asset(
            'assets/artwork/rider/edit-profile-camera.svg',
            excludeFromSemantics: true,
          ),
        ),
      ],
      field(name, 'Full Name', 263),
      field(phone, 'Phone Number', 331, keyboard: TextInputType.phone),
      field(email, 'Email Address', 399, keyboard: TextInputType.emailAddress),
    ],
    actions: [
      back(),
      action('Change profile photo', 207, 173, 34, 34, () => run(choosePhoto)),
      action('Change Password', 22, 524, 346, 56, () => go('forgot-password')),
      action(
        'Save Changes',
        22,
        720,
        346,
        58,
        () => run(() async {
          if (name.text.trim().length < 2) {
            throw StateError('Enter your full name');
          }
          await s.updateProfile(
            name: name.text.trim(),
            phone: phone.text.trim(),
            email: email.text.trim(),
            photoBase64: avatarDraft,
          );
          if (mounted) go('profile');
        }),
      ),
    ],
  );
  Widget companies() {
    final hidden = <String>{};
    final values = <String, String?>{};
    if (!s.previewMode) {
      for (var i = 0; i < 3; i++) {
        final layer = [
          'Company HungerStation',
          'Company Jahez',
          'Company Keeta',
        ][i];
        if (i >= s.companyRecords.length) {
          hidden.add(layer);
          continue;
        }
        final c = s.companyRecords[i];
        values[['HungerStation', 'Jahez', 'Keeta'][i]] = c['name'];
        values[['Code · HS001', 'Code · JH002', 'Code · KT003'][i]] =
            'Code · ${c['code']}';
        values[['H', 'J', 'K'][i]] = initials(c['name']).substring(0, 1);
      }
    }
    if (!s.previewMode) {
      hidden.addAll({
        'Company HungerStation',
        'Company Jahez',
        'Company Keeta',
      });
    }
    return RiderScene(
      scene: 'my-companies',
      overlays: s.previewMode
          ? []
          : [
              Positioned(
                left: 22,
                top: 216,
                width: 346,
                height: 224,
                child: liveCompanyRows(),
              ),
            ],
      values: values,
      hiddenLayers: hidden,
      actions: [
        back(),
        action('Add Company', 22, 462, 346, 56, () => go('link-company')),
      ],
    );
  }

  DateTime? tripTime(DeliveryTrip t) {
    final j = t.toJson();
    return DateTime.tryParse(
      (j['completed_at'] ?? j['started_at'] ?? j['created_at'])?.toString() ??
          '',
    )?.toLocal();
  }

  String tripSection(DeliveryTrip t) {
    final date = tripTime(t);
    if (date == null) return 'This Week';
    final now = DateTime.now();
    final start = DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(Duration(days: now.weekday - 1));
    if (!date.isBefore(start)) return 'This Week';
    if (!date.isBefore(start.subtract(const Duration(days: 7)))) {
      return 'Last Week';
    }
    return '${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][date.month - 1]} ${date.year}';
  }

  Widget liveTripRows(List<DeliveryTrip> records) => ListView(
    padding: EdgeInsets.zero,
    children: [
      for (var i = 0; i < records.length; i++) ...[
        if (i == 0 ||
            tripSection(records[i]) != tripSection(records[i - 1])) ...[
          if (i > 0) const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(
              tripSection(records[i]),
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: Color(0xFF7D7799),
                height: 18 / 14,
              ),
            ),
          ),
        ],
        SizedBox(
          height: 84 * MediaQuery.textScalerOf(context).scale(1),
          child: RiderScene(
            scene: 'my-trips',
            viewport: const Rect.fromLTWH(22, 210, 346, 84),
            visibleLayers: const {'Trip HS-T0582'},
            maxWidth: 346,
            values: {
              'H': initials(records[i].company).substring(0, 1),
              'HS-T0582': shortId(records[i].id),
              'Al-Rawdah → Al-Hamra':
                  '${records[i].pickup} → ${records[i].destination}',
              'Tue, 14 Jan 2026 · 10:42 AM': fmtDate(
                records[i].toJson()['completed_at'] ??
                    records[i].toJson()['started_at'] ??
                    records[i].toJson()['created_at'],
              ),
              'Completed': records[i].complete
                  ? 'Completed'
                  : records[i].status == 'active'
                  ? 'Monitoring'
                  : 'Planned',
            },
            textWidths: const {'Al-Rawdah → Al-Hamra': 162, 'HS-T0582': 160},
            actions: [
              action(
                shortId(records[i].id),
                22,
                210,
                346,
                84,
                () => run(() => openTrip(records[i])),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
      ],
    ],
  );
  Widget liveCompanyRows() => ListView.separated(
    padding: EdgeInsets.zero,
    itemCount: s.companyRecords.length,
    separatorBuilder: (_, _) => const SizedBox(height: 12),
    itemBuilder: (context, i) {
      final c = s.companyRecords[i];
      return SizedBox(
        height: 64,
        child: RiderScene(
          scene: 'my-companies',
          viewport: const Rect.fromLTWH(22, 216, 346, 64),
          visibleLayers: const {'Company HungerStation'},
          maxWidth: 346,
          values: {
            'H': initials(c['name']).substring(0, 1),
            'HungerStation': c['name'],
            'Code · HS001': 'Code · ${c['code']}',
          },
          textWidths: const {'HungerStation': 172},
        ),
      );
    },
  );
  Widget trips() {
    final filtered =
        s.trips
            .where(
              (t) => s.companyFilter == 'All' || t.company == s.companyFilter,
            )
            .toList()
          ..sort(
            (a, b) => (tripTime(b) ?? DateTime(1970)).compareTo(
              tripTime(a) ?? DateTime(1970),
            ),
          );
    final hidden = <String>{};
    final values = <String, String?>{};
    final actions = <SceneAction>[
      ...navigation(),
      action('Filter', 322, 58, 46, 46, () {
        s.companyFilter = 'All';
        setState(() {});
      }),
    ];
    const names = ['All', 'HungerStation', 'Jahez', 'Keeta'];
    const xs = [22.0, 82.0, 206.0, 280.0];
    const widths = [52.0, 116.0, 66.0, 66.0];
    for (var i = 0; i < 4; i++) {
      actions.add(
        action(names[i], xs[i], 118, widths[i], 34, () {
          s.companyFilter = names[i];
          setState(() {});
        }),
      );
    }
    if (!s.previewMode) {
      for (var i = 0; i < 3; i++) {
        final layer = ['Trip HS-T0582', 'Trip JZ-T0477', 'Trip KT-T0311'][i];
        if (i >= filtered.length) {
          hidden.add(layer);
          continue;
        }
        final t = filtered[i];
        values[['HS-T0582', 'JZ-T0477', 'KT-T0311'][i]] = shortId(t.id);
        values[[
              'Al-Rawdah → Al-Hamra',
              'Al-Balad → Al-Safa',
              'Al-Naseem → Al-Rawdah',
            ][i]] =
            '${t.pickup} → ${t.destination}';
        values[[
          'Tue, 14 Jan 2026 · 10:42 AM',
          'Tue, 14 Jan 2026 · 09:02 AM',
          'Sun, 11 Jan 2026 · 04:16 PM',
        ][i]] = fmtDate(
          t.toJson()['completed_at'] ?? t.toJson()['started_at'],
        );
        values[['Completed', 'Completed_2', 'Completed_3'][i]] = t.complete
            ? 'Completed'
            : t.status == 'active'
            ? 'Monitoring'
            : 'Planned';
        values[['H', 'J', 'K'][i]] = initials(t.company).substring(0, 1);
      }
    }
    for (var i = 0; s.previewMode && i < filtered.length.clamp(0, 3); i++) {
      actions.add(
        action(
          const ['HS-T0582', 'JZ-T0477', 'KT-T0311'][i],
          22,
          [210.0, 310.0, 460.0][i],
          346,
          84,
          () {
            final t = filtered[i];
            s.selectedTrip = DeliveryTrip(
              const ['HS-T0582', 'JZ-T0477', 'KT-T0311'][i],
              t.company,
              t.pickup,
              t.destination,
              t.distance,
              complete: true,
              status: 'completed',
            );
            go('trip-summary');
          },
        ),
      );
    }
    if (!s.previewMode) {
      hidden.addAll({'Trip HS-T0582', 'Trip JZ-T0477', 'Trip KT-T0311'});
      values['This Week'] = null;
      values['Last Week'] = null;
    }
    return RiderScene(
      scene: 'my-trips',
      paintOverrides: {
        for (var i = 0; i < names.length; i++)
          'Vector_${8 + i}': s.companyFilter == names[i]
              ? const Color(0xFF6D2BD9)
              : Colors.white,
      },
      textColors: {
        for (final name in names)
          name: s.companyFilter == name
              ? Colors.white
              : const Color(0xFF7D7799),
      },
      overlays: s.previewMode
          ? []
          : [
              if (s.demoMode)
                Positioned(
                  left: 22,
                  top: 164,
                  width: 346,
                  height: 46,
                  child: FilledButton(
                    onPressed: busy
                        ? null
                        : () => run(() async {
                            final demoTrip = await s.createDemoTrip();
                            if (mounted) await openTrip(demoTrip);
                          }),
                    child: const Text('New demo trip'),
                  ),
                ),
              Positioned(
                left: 22,
                top: s.demoMode ? 220 : 176,
                width: 346,
                height: s.demoMode ? 516 : 560,
                child: liveTripRows(filtered),
              ),
            ],
      values: values,
      hiddenLayers: hidden,
      actions: actions,
    );
  }

  Map<String, String?> tripValues() {
    final t = trip;
    if (s.previewMode) return {};
    return {
      'HungerStation': t?.company ?? '—',
      'H': t == null ? '—' : initials(t.company).substring(0, 1),
      'Trip ID: HS-T0582': t == null
          ? 'Trip ID: —'
          : 'Trip ID: ${shortId(t.id)}',
      'Al-Rawdah': t?.pickup ?? '—',
      'Al-Hamra': t?.destination ?? '—',
      'New': t?.complete == true
          ? 'Completed'
          : t?.status == 'active'
          ? 'Monitoring'
          : 'New',
      '6.3 km': t != null && t.distance > 0
          ? '${t.distance.toStringAsFixed(1)} km'
          : '—',
      '12 min': '—',
    };
  }

  Widget details() => RiderScene(
    scene: 'trip-details',
    values: tripValues(),
    hiddenLayers: s.previewMode ? {} : {'Route preview'},
    overlays: s.previewMode
        ? []
        : [liveMap(const Rect.fromLTWH(22, 472, 346, 208), planned: true)],
    actions: [
      back(),
      action('Generate Route', 22, 702, 346, 56, () => go('route')),
    ],
  );
  Widget route() => RiderScene(
    scene: 'route',
    values: tripValues(),
    hiddenLayers: s.previewMode
        ? {}
        : {'Map', 'Vector_24', 'Vector_25', 'Destination pin'},
    overlays: s.previewMode
        ? []
        : [liveMap(const Rect.fromLTWH(22, 116, 346, 462), planned: true)],
    actions: [back(), action('Start Trip', 22, 708, 346, 58, () => run(start))],
  );
  Widget progress() {
    final t = trip;
    final values = tripValues();
    if (!s.previewMode) {
      values.addAll({
        '47': s.speedKph?.toStringAsFixed(0) ?? '—',
        '60': t?.speedLimitKph?.toStringAsFixed(0) ?? '—',
        '3.1 km': t == null ? '—' : '${t.distance.toStringAsFixed(1)} km',
        '00:06:42': duration(tripDuration(t)),
        'Connected': s.gpsFixed
            ? (s.demoMode ? 'Simulated' : 'Connected')
            : 'Waiting',
        'Connected_2':
            s.telemetryAvailable && s.deviceStatus?['imu_connected'] == true
            ? 'Connected'
            : 'Disconnected',
        'Sending…': s.serverAvailable ? 'Sending…' : 'Offline',
      });
    }
    return RiderScene(
      scene: 'trip-in-progress',
      textColors: s.previewMode
          ? const {}
          : {
              'Connected': s.gpsFixed
                  ? const Color(0xFF15904D)
                  : const Color(0xFF9A94AE),
              'Connected_2':
                  s.gateway.bleConnected &&
                      s.telemetryAvailable &&
                      s.deviceStatus?['imu_connected'] == true
                  ? const Color(0xFF15904D)
                  : const Color(0xFF9A94AE),
              'Sending…': s.serverAvailable
                  ? const Color(0xFF2F6FE0)
                  : const Color(0xFF9A94AE),
            },
      paintOverrides: s.previewMode
          ? const {}
          : {
              'Vector_41': s.gpsFixed
                  ? const Color(0xFF15904D)
                  : const Color(0xFF9A94AE),
              'Vector_44':
                  s.gateway.bleConnected &&
                      s.telemetryAvailable &&
                      s.deviceStatus?['imu_connected'] == true
                  ? const Color(0xFF15904D)
                  : const Color(0xFF9A94AE),
              'Vector_47': s.serverAvailable
                  ? const Color(0xFF2F6FE0)
                  : const Color(0xFF9A94AE),
            },
      values: values,
      hiddenLayers: s.previewMode
          ? {}
          : {'Live map', 'Vector_34', 'Rider marker'},
      overlays: s.previewMode
          ? []
          : [liveMap(const Rect.fromLTWH(22, 384, 346, 130))],
      actions: [
        back(),
        action('End Trip', 22, 700, 346, 58, () => run(finish)),
      ],
    );
  }

  Widget summary() {
    final t = trip, values = tripValues(), hidden = <String>{};
    final overlay = <Widget>[];
    if (!s.previewMode) {
      final d = tripDuration(t), rows = s.tripDetail['samples'] as List? ?? [];
      final speeds = <double>[];
      var validPositions = 0;
      for (final row in rows) {
        if (row['fix_ok'] != 1 && row['fix_ok'] != true) continue;
        validPositions++;
        final speed = row['speed_mps'];
        if (speed is num && speed.isFinite && speed >= 0) {
          speeds.add(speed.toDouble());
        }
      }
      final mean = speeds.isEmpty
          ? null
          : speeds.reduce((a, b) => a + b) / speeds.length * 3.6;
      final groups = <String, int>{};
      for (final e in s.tripDetail['events'] as List? ?? []) {
        final kind = e['kind']?.toString() ?? 'Motion event';
        groups[kind] = (groups[kind] ?? 0) + 1;
      }
      final entries = groups.entries.toList();
      values.addAll({
        'Tue, 14 Jan 2026 · 10:24 AM – 10:42 AM': fmtDate(
          s.tripDetail['started_at'],
        ),
        '6.3 km': validPositions > 0 && t != null
            ? '${t.distance.toStringAsFixed(1)} km'
            : '—',
        '18 min': d == null ? '—' : '${d.inMinutes} min',
        '21 km/h': mean == null ? '—' : '${mean.toStringAsFixed(0)} km/h',
      });
      for (var i = 0; i < 2; i++) {
        if (i >= entries.length) {
          hidden.add(['Event Harsh Braking', 'Event Speeding'][i]);
          continue;
        }
        values[['Harsh Braking', 'Speeding'][i]] = entries[i].key;
        final count = entries[i].value;
        values[['1 event', '1 event_2'][i]] =
            '$count ${count == 1 ? 'event' : 'events'}';
      }
      hidden.addAll({'Route map', 'Vector_27', 'Vector_28', 'Group_7'});
      overlay.add(liveMap(const Rect.fromLTWH(22, 230, 346, 124)));
    }
    return RiderScene(
      scene: 'trip-summary',
      values: values,
      hiddenLayers: hidden,
      overlays: overlay,
      actions: [back(), action('Done', 22, 700, 346, 58, () => go('home'))],
    );
  }

  Widget dashboard() {
    final values = <String, String?>{},
        hidden = <String>{},
        elements = <String>{};
    final overlays = <Widget>[];
    if (!s.previewMode) {
      final now = DateTime.now(),
          day = DateTime(
            DateTime.now().year,
            DateTime.now().month,
            DateTime.now().day,
          );
      final monday = day.subtract(Duration(days: now.weekday - 1));
      final worked = workedBetween(monday, now),
          target = const Duration(hours: 40);
      final remainder = target - worked;
      final fraction = (worked.inSeconds / target.inSeconds).clamp(0.0, 1.0);
      values.addAll({
        '66%': '${(fraction * 100).round()}%',
        '26h 30m': duration(worked, hours: true),
        '13h 30m remaining':
            '${duration(remainder.isNegative ? Duration.zero : remainder, hours: true)} remaining',
        '92': '—',
        '21':
            '${s.trips.where((t) {
              final at = tripTime(t);
              return at != null && !at.isBefore(monday);
            }).length}',
        '4':
            '${s.events.where((e) {
              final at = DateTime.tryParse(e['captured_at']?.toString() ?? '')?.toLocal();
              return at != null && !at.isBefore(monday);
            }).length}',
      });
      hidden.addAll({'Event Harsh braking', 'Event Speeding'});
      elements.add('Vector_13');
      for (var i = 18; i <= 24; i++) {
        elements.add('Vector_$i');
      }
      overlays.add(
        Positioned(
          left: 50,
          top: 170,
          width: 112,
          height: 112,
          child: CustomPaint(painter: _WorkingHoursPainter(fraction: fraction)),
        ),
      );
      overlays.add(
        Positioned(
          left: 40,
          top: 374,
          width: 310,
          height: 88,
          child: CustomPaint(
            painter: _WorkingHoursPainter(
              hours: [
                for (var i = 0; i < 7; i++)
                  workedBetween(
                        monday.add(Duration(days: i)),
                        monday.add(Duration(days: i + 1)),
                      ).inSeconds /
                      3600,
              ],
              today: now.weekday - 1,
            ),
          ),
        ),
      );
    }
    return RiderScene(
      scene: 'dashboard',
      values: values,
      hiddenLayers: hidden,
      hiddenElements: elements,
      overlays: overlays,
      actions: [
        ...navigation(dashboard: true),
        action(
          'Notifications',
          320,
          58,
          48,
          48,
          () => toast(
            context,
            s.events.isEmpty
                ? 'No notifications'
                : '${s.events.length} recorded events',
          ),
        ),
        action('See All', 312, 624, 64, 44, () => go('my-trips')),
      ],
    );
  }
}

String initials(String value) => value
    .trim()
    .split(RegExp(r'\s+'))
    .where((s) => s.isNotEmpty)
    .take(2)
    .map((s) => s[0])
    .join()
    .toUpperCase();
String shortId(String value) =>
    value.length > 12 ? value.substring(0, 8).toUpperCase() : value;
String vector(dynamic v) => v is List
    ? v.map((x) => x is num ? x.toStringAsFixed(3) : '—').join('   ')
    : '—';

class _WorkingHoursPainter extends CustomPainter {
  _WorkingHoursPainter({this.fraction, this.hours, this.today = 0});
  final double? fraction;
  final List<double>? hours;
  final int today;
  @override
  void paint(Canvas canvas, Size size) {
    if (fraction != null) {
      final f = fraction!.clamp(0.0, 1.0);
      if (f > 0) {
        canvas.drawArc(
          Rect.fromCircle(center: const Offset(56, 56), radius: 50),
          -1.5707963267948966,
          6.283185307179586 * f,
          false,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 12
            ..strokeCap = StrokeCap.round,
        );
      }
      return;
    }
    final values = hours ?? [];
    for (var i = 0; i < values.length; i++) {
      final h = (values[i] / 8 * 88).clamp(0.0, 88.0);
      if (h <= 0) continue;
      final rect = Rect.fromLTWH(6 + i * 42, 88 - h, 26, h);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(h < 16 ? h / 2 : 8)),
        Paint()
          ..color = i == today
              ? const Color(0xFF6D2BD9)
              : const Color(0xFFB9A0EE),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WorkingHoursPainter old) {
    if (fraction != old.fraction ||
        today != old.today ||
        hours?.length != old.hours?.length) {
      return true;
    }
    for (var i = 0; i < (hours?.length ?? 0); i++) {
      if (hours![i] != old.hours![i]) return true;
    }
    return false;
  }
}
