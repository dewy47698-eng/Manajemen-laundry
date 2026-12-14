import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'firebase_config.dart';
import 'firebase_services.dart';
import 'laundry_models.dart';
import 'laundry_storage.dart';

const navy = Color(0xFF142B4A);
const blue = Color(0xFF3986E8);
const paleBlue = Color(0xFFEAF3FF);
const pageBackground = Color(0xFFF5F8FC);
const muted = Color(0xFF78869A);
const ink = Color(0xFF20344F);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final options = FirebaseConfig.currentPlatform;
  FirebaseServices? firebaseServices;
  String? firebaseStartupError;
  if (options != null) {
    try {
      firebaseServices = await _initializeFirebase(options);
    } on FirebaseException catch (error) {
      firebaseStartupError =
          'Inisialisasi Firebase gagal: ${error.message ?? error.code}';
    }
  } else if (FirebaseConfig.hasAnyConfiguration) {
    firebaseStartupError =
        'Konfigurasi Firebase untuk platform ini belum lengkap.';
  }
  runApp(
    LaundryApp(
      firebaseServices: firebaseServices,
      firebaseStartupError: firebaseStartupError,
    ),
  );
}

Future<FirebaseServices> _initializeFirebase(FirebaseOptions options) async {
  await Firebase.initializeApp(options: options);
  return FirebaseServices();
}

class LaundryApp extends StatefulWidget {
  const LaundryApp({
    this.firebaseServices,
    this.firebaseStartupError,
    super.key,
  });

  final FirebaseServices? firebaseServices;
  final String? firebaseStartupError;

  @override
  State<LaundryApp> createState() => _LaundryAppState();
}

class _LaundryAppState extends State<LaundryApp> {
  late final Future<(LaundryStorage, LaundryData)> _initialData = _loadData();
  String? _username;
  String? _role;
  String? _customerId;
  LaundryData? _firebaseData;

  Future<String?> _login(String username, String password) async {
    final services = widget.firebaseServices;
    if (services == null) {
      final login = username.trim().toLowerCase();
      final isAdmin = login == 'admin' && password == 'admin123';
      final isCustomer = login == 'pelanggan' && password == 'pelanggan123';
      if (!isAdmin && !isCustomer) {
        return 'Username atau password tidak sesuai.';
      }
      setState(() {
        _username = login;
        _role = isAdmin ? 'Admin' : 'Pelanggan';
        _customerId = isCustomer ? 'PLG-001' : null;
      });
      return null;
    }

    try {
      final credential = await services.auth.signInWithEmailAndPassword(
        email: username.trim(),
        password: password,
      );
      final user = credential.user;
      if (user == null) {
        return 'Autentikasi Firebase tidak mengembalikan akun.';
      }
      final profile = await services.getUserRole(user.uid);
      if (profile == null) {
        await services.auth.signOut();
        return 'Profil role Firebase belum disiapkan untuk akun ini.';
      }
      final role = switch (profile.role) {
        'admin' => 'Admin',
        'customer' || 'pelanggan' => 'Pelanggan',
        _ => null,
      };
      if (role == null || (role == 'Pelanggan' && profile.customerId == null)) {
        await services.auth.signOut();
        return 'Role akun Firebase tidak valid.';
      }
      final (_, localData) = await _initialData;
      final firebaseData = await services.loadOrMigrateLaundryData(
        localData: localData,
        role: role,
        customerId: profile.customerId,
      );
      setState(() {
        _username = profile.displayName ?? user.email ?? username.trim();
        _role = role;
        _customerId = profile.customerId;
        _firebaseData = firebaseData;
      });
      return null;
    } on FirebaseAuthException catch (error) {
      return switch (error.code) {
        'invalid-credential' ||
        'user-not-found' ||
        'wrong-password' => 'Email atau password tidak sesuai.',
        'invalid-email' => 'Format email tidak valid.',
        'user-disabled' => 'Akun ini dinonaktifkan.',
        _ => 'Login Firebase gagal: ${error.message ?? error.code}',
      };
    } on FirebaseException catch (error) {
      await services.auth.signOut();
      return 'Gagal memuat profil Firebase: ${error.message ?? error.code}';
    } on FormatException catch (error) {
      await services.auth.signOut();
      return 'Data Firebase tidak valid: ${error.message}';
    } on StateError catch (error) {
      await services.auth.signOut();
      return 'Data Firebase tidak dapat dimuat: $error';
    }
  }

  Future<void> _logout() async {
    await widget.firebaseServices?.auth.signOut();
    if (!mounted) return;
    setState(() {
      _username = null;
      _role = null;
      _customerId = null;
      _firebaseData = null;
    });
  }

  Future<(LaundryStorage, LaundryData)> _loadData() async {
    final storage = await LaundryStorage.open();
    return (storage, await storage.load());
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Laundry Management System',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: pageBackground,
        colorScheme: ColorScheme.fromSeed(seedColor: blue),
        fontFamily: 'Roboto',
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          foregroundColor: navy,
          elevation: 0,
          surfaceTintColor: Colors.transparent,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFFF7F9FC),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFFE6EBF2)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFFE6EBF2)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: blue, width: 1.5),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 13,
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: blue,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(11),
            ),
          ),
        ),
      ),
      home: FutureBuilder<(LaundryStorage, LaundryData)>(
        future: _initialData,
        builder: (context, snapshot) {
          if (widget.firebaseStartupError != null) {
            return _ErrorPage(error: widget.firebaseStartupError!);
          }
          if (snapshot.hasError) {
            return _ErrorPage(error: snapshot.error.toString());
          }
          if (!snapshot.hasData) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }
          final (storage, localData) = snapshot.data!;
          final data = _firebaseData ?? localData;
          if (_username == null || _role == null) {
            return LoginPage(
              businessName: data.businessName,
              firebaseAuthEnabled: widget.firebaseServices != null,
              onLogin: _login,
            );
          }
          return LaundryHome(
            storage: storage,
            data: data,
            username: _username!,
            role: _role!,
            customerId: _customerId,
            firebaseServices: widget.firebaseServices,
            onLogout: _logout,
          );
        },
      ),
    );
  }
}

class LoginPage extends StatefulWidget {
  const LoginPage({
    required this.businessName,
    required this.firebaseAuthEnabled,
    required this.onLogin,
    super.key,
  });

  final String businessName;
  final bool firebaseAuthEnabled;
  final Future<String?> Function(String username, String password) onLogin;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _showPassword = false;
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _error = null;
    });
    final error = await widget.onLogin(_username.text, _password.text);
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 900;
          return Row(
            children: [
              if (!compact)
                Expanded(
                  child: Container(
                    color: navy,
                    padding: const EdgeInsets.all(56),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const _BrandMark(large: true),
                        const SizedBox(height: 52),
                        const Text(
                          'Bisnis laundry,\nlebih mudah dikelola.',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 42,
                            height: 1.2,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 18),
                        const Text(
                          'Kelola pesanan, pelanggan, pembayaran, dan laporan '
                          'dalam satu dashboard yang praktis.',
                          style: TextStyle(
                            color: Color(0xFFB8C9DE),
                            fontSize: 16,
                            height: 1.6,
                          ),
                        ),
                        const SizedBox(height: 44),
                        const _LoginPerk(
                          icon: Icons.local_laundry_service_rounded,
                          label: 'Pantau progres setiap pesanan',
                        ),
                        const SizedBox(height: 15),
                        const _LoginPerk(
                          icon: Icons.payments_rounded,
                          label: 'Catat pembayaran lebih akurat',
                        ),
                        const SizedBox(height: 15),
                        const _LoginPerk(
                          icon: Icons.insights_rounded,
                          label: 'Lihat ringkasan usaha kapan saja',
                        ),
                      ],
                    ),
                  ),
                ),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(28),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 410),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (compact) ...[
                            _BrandMark(
                              large: false,
                              businessName: widget.businessName,
                            ),
                            const SizedBox(height: 42),
                          ] else ...[
                            Text(
                              widget.businessName,
                              style: const TextStyle(
                                color: muted,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 44),
                          ],
                          const Text(
                            'Selamat datang 👋',
                            style: TextStyle(
                              color: navy,
                              fontSize: 29,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 9),
                          const Text(
                            'Masuk untuk melanjutkan ke dashboard laundry.',
                            style: TextStyle(color: muted, fontSize: 14),
                          ),
                          const SizedBox(height: 30),
                          Text(
                            widget.firebaseAuthEnabled ? 'Email' : 'Username',
                            style: TextStyle(
                              color: ink,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _username,
                            keyboardType: widget.firebaseAuthEnabled
                                ? TextInputType.emailAddress
                                : TextInputType.text,
                            textInputAction: TextInputAction.next,
                            decoration: InputDecoration(
                              hintText: widget.firebaseAuthEnabled
                                  ? 'Masukkan email Firebase'
                                  : 'Masukkan username',
                              prefixIcon: Icon(Icons.person_outline_rounded),
                            ),
                          ),
                          const SizedBox(height: 19),
                          const Text(
                            'Password',
                            style: TextStyle(
                              color: ink,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _password,
                            obscureText: !_showPassword,
                            onSubmitted: (_) => _submit(),
                            decoration: InputDecoration(
                              hintText: 'Masukkan password',
                              prefixIcon: const Icon(Icons.lock_outline),
                              suffixIcon: IconButton(
                                onPressed: () => setState(
                                  () => _showPassword = !_showPassword,
                                ),
                                icon: Icon(
                                  _showPassword
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined,
                                ),
                              ),
                            ),
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: 12),
                            Text(
                              _error!,
                              style: const TextStyle(
                                color: Color(0xFFC74848),
                                fontSize: 13,
                              ),
                            ),
                          ],
                          const SizedBox(height: 24),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton(
                              key: const ValueKey('loginButton'),
                              onPressed: _submitting ? null : _submit,
                              child: _submitting
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Text(
                                      'Masuk ke aplikasi',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                            ),
                          ),
                          const SizedBox(height: 24),
                          if (!widget.firebaseAuthEnabled)
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(15),
                              decoration: BoxDecoration(
                                color: paleBlue,
                                borderRadius: BorderRadius.circular(13),
                              ),
                              child: const Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Akun demo',
                                    style: TextStyle(
                                      color: navy,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  SizedBox(height: 6),
                                  Text(
                                    'Admin: admin / admin123\n'
                                    'Pelanggan: pelanggan / pelanggan123',
                                    style: TextStyle(
                                      color: Color(0xFF52657D),
                                      height: 1.5,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _LoginPerk extends StatelessWidget {
  const _LoginPerk({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 20, color: const Color(0xFF77B5FF)),
      const SizedBox(width: 12),
      Expanded(
        child: Text(label, style: const TextStyle(color: Color(0xFFDCE7F4))),
      ),
    ],
  );
}

class _BrandMark extends StatelessWidget {
  const _BrandMark({required this.large, this.businessName = 'Laundry'});
  final bool large;
  final String businessName;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: large ? 54 : 44,
        height: large ? 54 : 44,
        decoration: BoxDecoration(
          color: blue,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Icon(
          Icons.local_laundry_service_rounded,
          color: Colors.white,
          size: large ? 30 : 25,
        ),
      ),
      const SizedBox(width: 13),
      Text(
        large ? 'Laundry\nManagement' : businessName,
        style: TextStyle(
          color: large ? Colors.white : navy,
          height: 1.2,
          fontWeight: FontWeight.w700,
          fontSize: large ? 21 : 18,
        ),
      ),
    ],
  );
}

class LaundryHome extends StatefulWidget {
  const LaundryHome({
    required this.storage,
    required this.data,
    required this.username,
    required this.role,
    required this.customerId,
    required this.firebaseServices,
    required this.onLogout,
    super.key,
  });

  final LaundryStorage storage;
  final LaundryData data;
  final String username;
  final String role;
  final String? customerId;
  final FirebaseServices? firebaseServices;
  final Future<void> Function() onLogout;

  @override
  State<LaundryHome> createState() => _LaundryHomeState();
}

class _LaundryHomeState extends State<LaundryHome> {
  int _selectedPage = 0;
  int _pendingSaves = 0;
  bool _saving = false;
  bool _refreshQueued = false;
  Future<void> _saveQueue = Future<void>.value();
  StreamSubscription<int>? _syncSubscription;
  late LaundryData _syncedData;

  bool get _isAdmin => widget.role == 'Admin';
  bool get _isCustomer => widget.role == 'Pelanggan';

  @override
  void initState() {
    super.initState();
    _syncedData = _copyLaundryData(widget.data);
    final services = widget.firebaseServices;
    if (services != null) {
      _syncSubscription = services.watchLaundryRevision().listen(
        (revision) {
          if (revision > 0) _refreshFromFirebase();
        },
        onError: (Object error) {
          if (mounted) _notify('Gagal menerima pembaruan Firebase: $error');
        },
      );
    }
  }

  @override
  void dispose() {
    _syncSubscription?.cancel();
    super.dispose();
  }

  LaundryCustomer? get _customerProfile {
    for (final customer in widget.data.customers) {
      if (customer.id == widget.customerId) return customer;
    }
    if (_isCustomer) {
      return LaundryCustomer(
        id: widget.customerId ?? 'PLG-001',
        name: widget.username == 'pelanggan' ? 'Nadia Putri' : widget.username,
        phone: '',
        address: '',
      );
    }
    return null;
  }

  List<_NavItem> get _navItems {
    if (_isCustomer) {
      return const [
        _NavItem('Dashboard', Icons.space_dashboard_outlined),
        _NavItem('Pesan Laundry', Icons.add_shopping_cart_outlined),
        _NavItem('Pesanan Saya', Icons.receipt_long_outlined),
      ];
    }
    return [
      const _NavItem('Dashboard', Icons.space_dashboard_outlined),
      const _NavItem('Pesanan & Pelanggan', Icons.groups_2_outlined),
      if (_isAdmin)
        const _NavItem('Layanan', Icons.local_laundry_service_outlined),
      const _NavItem('Riwayat', Icons.receipt_long_outlined),
      if (_isAdmin) const _NavItem('Laporan', Icons.bar_chart_rounded),
      if (_isAdmin)
        const _NavItem('Verifikasi pembayaran', Icons.fact_check_outlined),
      if (_isAdmin)
        const _NavItem('Pengaturan Pembayaran', Icons.qr_code_2_rounded),
      if (_isAdmin) const _NavItem('Pengaturan', Icons.settings_outlined),
    ];
  }

  LaundryData get _visibleData {
    if (!_isCustomer) return widget.data;
    final visibleCustomer = widget.data.customers
        .where((customer) => customer.id == widget.customerId)
        .toList();
    return LaundryData(
      customers: visibleCustomer,
      services: widget.data.services,
      orders: widget.data.orders
          .where((order) => order.customerId == widget.customerId)
          .toList(),
      businessName: widget.data.businessName,
      businessAddress: widget.data.businessAddress,
      businessPhone: widget.data.businessPhone,
      bankName: widget.data.bankName,
      bankAccount: widget.data.bankAccount,
      bankAccountName: widget.data.bankAccountName,
      demoDataCleared: widget.data.demoDataCleared,
    );
  }

  Future<bool> _save() async {
    if (mounted) {
      setState(() {
        _pendingSaves++;
        _saving = true;
      });
    }
    var succeeded = true;
    final operation = _saveQueue.then((_) async {
      try {
        await widget.firebaseServices?.syncLaundryData(
          data: widget.data,
          previousData: _syncedData,
          role: widget.role,
          customerId: widget.customerId,
        );
        await widget.storage.save(widget.data);
        _syncedData = _copyLaundryData(widget.data);
      } catch (error) {
        succeeded = false;
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Gagal menyimpan perubahan: $error')),
          );
        }
      }
    });
    _saveQueue = operation;
    await operation;
    if (mounted) {
      setState(() {
        _pendingSaves--;
        _saving = _pendingSaves > 0;
      });
    }
    if (_refreshQueued && mounted && !_saving) {
      _refreshQueued = false;
      unawaited(_refreshFromFirebase());
    }
    return succeeded;
  }

  Future<void> _refreshFromFirebase() async {
    if (_saving) {
      _refreshQueued = true;
      return;
    }
    final services = widget.firebaseServices;
    if (services == null) return;
    try {
      final remoteData = await services.loadLaundryData(
        role: widget.role,
        customerId: widget.customerId,
      );
      if (!mounted) return;
      setState(() {
        widget.data.customers
          ..clear()
          ..addAll(remoteData.customers);
        widget.data.services
          ..clear()
          ..addAll(remoteData.services);
        widget.data.orders
          ..clear()
          ..addAll(remoteData.orders);
        widget.data.businessName = remoteData.businessName;
        widget.data.businessAddress = remoteData.businessAddress;
        widget.data.businessPhone = remoteData.businessPhone;
        widget.data.bankName = remoteData.bankName;
        widget.data.bankAccount = remoteData.bankAccount;
        widget.data.bankAccountName = remoteData.bankAccountName;
        widget.data.demoDataCleared = remoteData.demoDataCleared;
        _syncedData = _copyLaundryData(remoteData);
      });
      await widget.storage.save(widget.data);
    } on FirebaseException catch (error) {
      if (mounted) {
        _notify(
          'Gagal menyegarkan data Firebase: ${error.message ?? error.code}',
        );
      }
    } on FormatException catch (error) {
      if (mounted) _notify('Data Firebase tidak valid: ${error.message}');
    } on StateError catch (error) {
      if (mounted) _notify('Data Firebase tidak dapat dimuat: $error');
    }
  }

  LaundryData _copyLaundryData(LaundryData source) => LaundryData(
    customers: source.customers
        .map(
          (item) => LaundryCustomer.fromJson(
            Map<String, dynamic>.from(item.toJson()),
          ),
        )
        .toList(),
    services: source.services
        .map(
          (item) =>
              LaundryService.fromJson(Map<String, dynamic>.from(item.toJson())),
        )
        .toList(),
    orders: source.orders
        .map(
          (item) =>
              LaundryOrder.fromJson(Map<String, dynamic>.from(item.toJson())),
        )
        .toList(),
    businessName: source.businessName,
    businessAddress: source.businessAddress,
    businessPhone: source.businessPhone,
    bankName: source.bankName,
    bankAccount: source.bankAccount,
    bankAccountName: source.bankAccountName,
    demoDataCleared: source.demoDataCleared,
  );

  void _notify(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _addOrder(LaundryOrder order) async {
    setState(() => widget.data.orders.insert(0, order));
    if (await _save()) {
      _notify('Transaksi ${order.id} berhasil disimpan.');
    }
  }

  Future<bool> _updateOrder(LaundryOrder updated) async {
    final index = widget.data.orders.indexWhere(
      (item) => item.id == updated.id,
    );
    if (index < 0) return false;
    setState(() => widget.data.orders[index] = updated);
    return _save();
  }

  Future<void> _editCustomer([LaundryCustomer? customer]) async {
    final result = await showDialog<LaundryCustomer>(
      context: context,
      builder: (context) => _CustomerDialog(customer: customer),
    );
    if (result == null) return;
    setState(() {
      if (customer == null) {
        widget.data.customers.add(result);
      } else {
        final index = widget.data.customers.indexWhere(
          (item) => item.id == customer.id,
        );
        if (index >= 0) widget.data.customers[index] = result;
      }
    });
    if (await _save()) {
      _notify(
        customer == null
            ? 'Pelanggan ${result.name} berhasil ditambahkan.'
            : 'Data pelanggan ${result.name} berhasil diperbarui.',
      );
    }
  }

  Future<void> _deleteCustomer(LaundryCustomer customer) async {
    if (widget.data.orders.any((order) => order.customerId == customer.id)) {
      _notify(
        'Pelanggan tidak dapat dihapus karena masih terhubung dengan pesanan.',
      );
      return;
    }
    final confirmed = await _confirmDelete(customer.name);
    if (!confirmed) return;
    setState(
      () => widget.data.customers.removeWhere((item) => item.id == customer.id),
    );
    if (await _save()) {
      _notify('Pelanggan ${customer.name} berhasil dihapus.');
    }
  }

  Future<void> _editService([LaundryService? service]) async {
    final result = await showDialog<LaundryService>(
      context: context,
      builder: (context) => _ServiceDialog(service: service),
    );
    if (result == null) return;
    setState(() {
      if (service == null) {
        widget.data.services.add(result);
      } else {
        final index = widget.data.services.indexWhere(
          (item) => item.id == service.id,
        );
        if (index >= 0) widget.data.services[index] = result;
      }
    });
    if (await _save()) {
      _notify(
        service == null
            ? 'Layanan ${result.name} berhasil ditambahkan.'
            : 'Layanan ${result.name} berhasil diperbarui.',
      );
    }
  }

  Future<void> _deleteService(LaundryService service) async {
    final confirmed = await _confirmDelete(service.name);
    if (!confirmed) return;
    setState(
      () => widget.data.services.removeWhere((item) => item.id == service.id),
    );
    if (await _save()) {
      _notify('Layanan ${service.name} berhasil dihapus.');
    }
  }

  Future<bool> _confirmDelete(String name) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Hapus data?'),
          content: Text(
            'Data "$name" akan dihapus. Tindakan ini tidak dapat '
            'dibatalkan.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Batal'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Hapus'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _newOrder() async {
    if (widget.data.customers.isEmpty || widget.data.services.isEmpty) {
      _notify('Tambahkan pelanggan dan layanan sebelum membuat transaksi.');
      return;
    }
    final order = await showDialog<LaundryOrder>(
      context: context,
      builder: (context) => _OrderDialog(
        customers: widget.data.customers,
        services: widget.data.services,
        existingIds: widget.data.orders.map((item) => item.id).toSet(),
      ),
    );
    if (order != null) await _addOrder(order);
  }

  Future<void> _placeCustomerOrder(LaundryService selectedService) async {
    final customer = _customerProfile;
    if (customer == null) {
      _notify('Profil pelanggan tidak ditemukan.');
      return;
    }
    final order = await showDialog<LaundryOrder>(
      context: context,
      builder: (context) => _CustomerOrderDialog(
        customer: customer,
        services: widget.data.services,
        initialService: selectedService,
        existingIds: widget.data.orders.map((item) => item.id).toSet(),
      ),
    );
    if (order == null) return;
    final index = widget.data.customers.indexWhere(
      (item) => item.id == customer.id,
    );
    setState(() {
      if (index >= 0) {
        widget.data.customers[index] = LaundryCustomer(
          id: customer.id,
          name: customer.name,
          phone: order.phone,
          address: order.address,
        );
      } else {
        widget.data.customers.add(
          LaundryCustomer(
            id: customer.id,
            name: customer.name,
            phone: order.phone,
            address: order.address,
          ),
        );
      }
      widget.data.orders.insert(0, order);
    });
    if (!await _save()) return;
    _notify('Pesanan ${order.id} berhasil dikirim.');
  }

  Future<void> _takePayment(LaundryOrder order) async {
    final latestIndex = widget.data.orders.indexWhere(
      (item) => item.id == order.id,
    );
    if (latestIndex >= 0) order = widget.data.orders[latestIndex];
    if (order.isPaid || order.paymentMethod != 'Tunai') {
      _notify('Pesanan ini tidak menunggu pembayaran tunai.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Konfirmasi pembayaran tunai'),
        content: Text(
          'Pastikan pembayaran sebesar ${formatRupiah(order.balance)} '
          'untuk pesanan ${order.id} sudah benar-benar diterima.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Tunai diterima'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final services = widget.firebaseServices;
    if (services != null) {
      try {
        await services.confirmCashPayment(order.id);
        await _refreshFromFirebase();
        if (mounted)
          _notify('Pembayaran tunai ${order.id} telah dikonfirmasi.');
      } on FirebaseFunctionsException catch (error) {
        if (mounted) {
          _notify(
            'Pembayaran tunai tidak dapat dikonfirmasi: '
            '${error.message ?? error.code}',
          );
        }
      } on FirebaseException catch (error) {
        if (mounted) {
          _notify(
            'Pembayaran tunai tidak dapat dikonfirmasi: '
            '${error.message ?? error.code}',
          );
        }
      }

      return;
    }

    final paymentTime = DateTime.now();
    final payment = LaundryPayment(
      amount: order.balance,
      method: 'Tunai',
      paidAt: paymentTime,
      status: 'Lunas',
    );
    if (await _updateOrder(
      order.copyWith(paid: order.total, payments: [...order.payments, payment]),
    )) {
      _notify('Pembayaran tunai ${order.id} telah dikonfirmasi.');
    }
  }

  Future<void> _approvePayment(
    LaundryOrder order,
    LaundryPayment payment,
  ) async {
    final payments = order.payments
        .map(
          (item) => item == payment
              ? LaundryPayment(
                  amount: item.amount,
                  method: item.method,
                  paidAt: item.paidAt,
                  status: 'Lunas',
                  proofBase64: item.proofBase64,
                  proofName: item.proofName,
                  proofDownloadUrl: item.proofDownloadUrl,
                  proofStoragePath: item.proofStoragePath,
                  providerOrderId: item.providerOrderId,
                  transactionId: item.transactionId,
                  checkoutUrl: item.checkoutUrl,
                )
              : item,
        )
        .toList();
    final paid = (order.paid + payment.amount).clamp(0, order.total);
    if (await _updateOrder(order.copyWith(paid: paid, payments: payments))) {
      _notify('Bukti pembayaran ${order.id} telah disetujui.');
    }
  }

  Future<void> _rejectPayment(
    LaundryOrder order,
    LaundryPayment payment,
  ) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (context) {
        final controller = TextEditingController();
        return AlertDialog(
          title: const Text('Tolak bukti pembayaran?'),
          content: TextField(
            controller: controller,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Alasan penolakan'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, controller.text.trim()),
              child: const Text('Tolak bukti'),
            ),
          ],
        );
      },
    );
    if (reason == null || reason.isEmpty) return;
    final payments = order.payments
        .map(
          (item) => item == payment
              ? LaundryPayment(
                  amount: item.amount,
                  method: item.method,
                  paidAt: item.paidAt,
                  status: 'Ditolak',
                  proofBase64: item.proofBase64,
                  proofName: item.proofName,
                  proofDownloadUrl: item.proofDownloadUrl,
                  proofStoragePath: item.proofStoragePath,
                  rejectionReason: reason,
                  providerOrderId: item.providerOrderId,
                  transactionId: item.transactionId,
                  checkoutUrl: item.checkoutUrl,
                )
              : item,
        )
        .toList();
    if (await _updateOrder(order.copyWith(payments: payments))) {
      _notify('Bukti pembayaran ${order.id} telah ditolak.');
    }
  }

  Future<void> _makeCustomerPayment(LaundryOrder order) async {
    final selection = await showDialog<_CustomerPaymentSelection>(
      context: context,
      builder: (context) => _CustomerPaymentDialog(
        order: order,
        storage: widget.storage,
        firebaseServices: widget.firebaseServices,
      ),
    );
    if (selection == null) return;
    final index = widget.data.orders.indexWhere((item) => item.id == order.id);
    if (index < 0) return;
    final payment = selection.method == 'QRIS'
        ? LaundryPayment(
            amount: order.balance,
            method: 'QRIS',
            paidAt: DateTime.now(),
            status: 'Menunggu Verifikasi',
            proofBase64: selection.proofBase64,
            proofName: selection.proofName,
          )
        : null;
    setState(() {
      widget.data.orders[index] = order.copyWith(
        paymentMethod: selection.method,
        status: 'Menunggu Pembayaran',
        payments: payment == null
            ? order.payments
            : [...order.payments, payment],
      );
    });
    if (await _save()) {
      _notify(
        selection.method == 'QRIS'
            ? 'Bukti pembayaran QRIS dikirim dan menunggu konfirmasi admin.'
            : 'Metode pembayaran pesanan ${order.id} diatur ke Tunai.',
      );
    }
  }

  Widget _currentPage() {
    final page = _navItems[_selectedPage].label;
    switch (page) {
      case 'Dashboard':
        return _DashboardPage(
          data: _visibleData,
          customerName: _customerProfile?.name ?? widget.username,
          onNewOrder: _isCustomer ? null : _newOrder,
          customerView: _isCustomer,
          onLogout: _isCustomer ? widget.onLogout : null,
        );
      case 'Pesan Laundry':
        return _CustomerServicesPage(
          services: widget.data.services,
          onOrder: _placeCustomerOrder,
        );
      case 'Pesanan Saya':
        return _OrdersPage(
          data: _visibleData,
          onNewOrder: _newOrder,
          onUpdateOrder: _updateOrder,
          onPayment: _makeCustomerPayment,
          onNotice: _notify,
          historyMode: false,
          customerView: true,
        );
      case 'Pesanan & Pelanggan':
        return _OrdersAndCustomersPage(
          data: widget.data,
          onNewOrder: _newOrder,
          onUpdateOrder: _updateOrder,
          onPayment: _takePayment,
          onNotice: _notify,
          onAddCustomer: () => _editCustomer(),
          onEditCustomer: _editCustomer,
          onDeleteCustomer: _deleteCustomer,
        );
      case 'Layanan':
        return _ServicesPage(
          services: widget.data.services,
          onAdd: () => _editService(),
          onEdit: _editService,
          onDelete: _deleteService,
        );
      case 'Riwayat':
        return _OrdersPage(
          data: widget.data,
          onNewOrder: _newOrder,
          onUpdateOrder: _updateOrder,
          onPayment: _takePayment,
          onNotice: _notify,
          historyMode: true,
          customerView: false,
        );
      case 'Laporan':
        return _ReportsPage(data: widget.data);
      case 'Verifikasi pembayaran':
        return _PaymentVerificationPage(
          orders: widget.data.orders,
          onMarkCashPaid: _takePayment,
          onApprovePayment: _approvePayment,
          onRejectPayment: _rejectPayment,
        );
      case 'Pengaturan Pembayaran':
        return _PaymentSettingsPage(
          firebaseServices: widget.firebaseServices,
          storage: widget.storage,
        );
      case 'Pengaturan':
        return _SettingsPage(
          data: widget.data,
          onSave: _save,
          onLogout: widget.onLogout,
          firebaseAuthEnabled: widget.firebaseServices != null,
        );
      default:
        return const SizedBox.shrink();
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 850;
        final current = _navItems[_selectedPage];
        return Scaffold(
          appBar: compact
              ? AppBar(
                  title: Text(
                    current.label,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  actions: [
                    if (_saving)
                      const Padding(
                        padding: EdgeInsets.only(right: 16),
                        child: Center(
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      ),
                  ],
                )
              : null,
          bottomNavigationBar: compact
              ? _MobileBottomNavigation(
                  items: _navItems,
                  selectedIndex: _selectedPage,
                  isAdmin: _isAdmin,
                  username: widget.username,
                  role: widget.role,
                  onSelect: (index) => setState(() => _selectedPage = index),
                  onLogout: widget.onLogout,
                )
              : null,
          body: Row(
            children: [
              if (!compact)
                SizedBox(
                  width: 252,
                  child: _Sidebar(
                    businessName: widget.data.businessName,
                    role: widget.role,
                    username: widget.username,
                    items: _navItems,
                    selectedIndex: _selectedPage,
                    onSelect: (index) => setState(() => _selectedPage = index),
                    onLogout: widget.onLogout,
                  ),
                ),
              Expanded(
                child: Column(
                  children: [
                    if (!compact)
                      _TopBar(
                        title: current.label,
                        user: widget.username,
                        role: widget.role,
                        saving: _saving,
                        onLogout: widget.onLogout,
                      ),
                    Expanded(child: _currentPage()),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MobileBottomNavigation extends StatelessWidget {
  const _MobileBottomNavigation({
    required this.items,
    required this.selectedIndex,
    required this.isAdmin,
    required this.username,
    required this.role,
    required this.onSelect,
    required this.onLogout,
  });

  final List<_NavItem> items;
  final int selectedIndex;
  final bool isAdmin;
  final String username;
  final String role;
  final ValueChanged<int> onSelect;
  final VoidCallback onLogout;

  List<int> get _primaryIndices {
    if (items.length <= 4) {
      return List<int>.generate(items.length, (index) => index);
    }
    return isAdmin ? const [0, 1, 2, 3] : const [0, 1, 2];
  }

  bool get _moreSelected =>
      !_primaryIndices.contains(selectedIndex) && items.length > 4;

  Future<void> _showMore(BuildContext context) async {
    final index = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$username · $role',
                style: const TextStyle(
                  color: navy,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              for (var itemIndex = 0; itemIndex < items.length; itemIndex++)
                if (!_primaryIndices.contains(itemIndex))
                  ListTile(
                    leading: Icon(items[itemIndex].icon),
                    title: Text(items[itemIndex].label),
                    selected: selectedIndex == itemIndex,
                    selectedColor: blue,
                    onTap: () => Navigator.pop(context, itemIndex),
                  ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.logout_rounded),
                title: const Text('Keluar'),
                onTap: () {
                  Navigator.pop(context);
                  onLogout();
                },
              ),
            ],
          ),
        ),
      ),
    );
    if (index != null) onSelect(index);
  }

  @override
  Widget build(BuildContext context) {
    final destinations = <Widget>[
      for (final index in _primaryIndices)
        _MobileNavigationItem(
          item: items[index],
          selected: selectedIndex == index,
          onTap: () => onSelect(index),
        ),
      if (items.length > 4)
        _MobileNavigationItem(
          item: const _NavItem('Lainnya', Icons.more_horiz_rounded),
          selected: _moreSelected,
          onTap: () => _showMore(context),
        ),
    ];

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFE6EBF2))),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: destinations,
        ),
      ),
    );
  }
}

class _MobileNavigationItem extends StatelessWidget {
  const _MobileNavigationItem({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final _NavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(item.icon, size: 22, color: selected ? blue : muted),
            const SizedBox(height: 3),
            Text(
              item.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: selected ? blue : muted,
                fontSize: 10,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _NavItem {
  const _NavItem(this.label, this.icon);
  final String label;
  final IconData icon;
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.businessName,
    required this.role,
    required this.username,
    required this.items,
    required this.selectedIndex,
    required this.onSelect,
    required this.onLogout,
  });
  final String businessName;
  final String role;
  final String username;
  final List<_NavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) => Container(
    color: navy,
    child: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(19, 20, 14, 26),
            child: Row(
              children: [
                Container(
                  width: 43,
                  height: 43,
                  decoration: BoxDecoration(
                    color: blue,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: const Icon(
                    Icons.local_laundry_service_rounded,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    businessName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(22, 0, 0, 10),
                    child: Text(
                      'MENU UTAMA',
                      style: TextStyle(
                        fontSize: 10,
                        letterSpacing: 1.3,
                        color: Color(0xFF91A6BF),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  for (var index = 0; index < items.length; index++)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 3,
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => onSelect(index),
                        child: Container(
                          height: 46,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: selectedIndex == index
                                ? const Color(0xFF2E4C70)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                items[index].icon,
                                size: 19,
                                color: selectedIndex == index
                                    ? Colors.white
                                    : const Color(0xFFAFBED0),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  items[index].label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: selectedIndex == index
                                        ? Colors.white
                                        : const Color(0xFFCAD5E2),
                                    fontSize: 13,
                                    fontWeight: selectedIndex == index
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Container(
            margin: const EdgeInsets.all(13),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF203D60),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: const Color(0xFF42648A),
                  child: Text(
                    username.substring(0, 1).toUpperCase(),
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        username,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        role,
                        style: const TextStyle(
                          color: Color(0xFFB7C7D9),
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Keluar',
                  onPressed: onLogout,
                  icon: const Icon(
                    Icons.logout_rounded,
                    size: 18,
                    color: Color(0xFFCAD5E2),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.user,
    required this.role,
    required this.saving,
    required this.onLogout,
  });
  final String title;
  final String user;
  final String role;
  final bool saving;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) => Container(
    height: 70,
    padding: const EdgeInsets.symmetric(horizontal: 30),
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(bottom: BorderSide(color: Color(0xFFEAEFF5))),
    ),
    child: Row(
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 18,
            color: navy,
            fontWeight: FontWeight.w700,
          ),
        ),
        const Spacer(),
        if (saving)
          const Padding(
            padding: EdgeInsets.only(right: 15),
            child: SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        Container(
          width: 36,
          height: 36,
          decoration: const BoxDecoration(
            color: paleBlue,
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.person_outline, color: blue, size: 20),
        ),
        const SizedBox(width: 10),
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              user,
              style: const TextStyle(
                color: ink,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(role, style: const TextStyle(color: muted, fontSize: 11)),
          ],
        ),
        const SizedBox(width: 13),
        IconButton(
          tooltip: 'Keluar',
          onPressed: onLogout,
          icon: const Icon(Icons.logout_rounded, color: muted, size: 20),
        ),
      ],
    ),
  );
}

class _DashboardPage extends StatelessWidget {
  const _DashboardPage({
    required this.data,
    required this.customerName,
    required this.onNewOrder,
    required this.customerView,
    this.onLogout,
  });
  final LaundryData data;
  final String customerName;
  final VoidCallback? onNewOrder;
  final bool customerView;
  final VoidCallback? onLogout;

  Future<void> _confirmLogout(
    BuildContext context,
    VoidCallback? onLogout,
  ) async {
    if (onLogout == null) return;
    final confirmed =
        await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Konfirmasi Logout'),
            content: const Text('Apakah Anda yakin ingin keluar?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Batal'),
              ),
              FilledButton.icon(
                onPressed: () => Navigator.pop(context, true),
                icon: const Icon(Icons.logout_rounded, size: 18),
                label: const Text('Ya, Logout'),
              ),
            ],
          ),
        ) ??
        false;
    if (confirmed) onLogout();
  }

  @override
  Widget build(BuildContext context) {
    final orders = data.orders;
    final customerProcessing = orders
        .where(
          (item) =>
              orderStatuses.contains(item.status) &&
              !_isReadyStatus(item.status) &&
              !_isFinalStatus(item.status),
        )
        .length;
    final customerCompleted = orders
        .where((item) => _isFinalStatus(item.status))
        .length;
    final dashboardOrders = orders
        .where(
          (item) =>
              item.status != 'Menunggu Konfirmasi' && item.status != 'Ditolak',
        )
        .toList();
    final today = DateTime.now();
    final revenueEntries = orders.expand(_revenueEntries).toList();
    final todayRevenue = revenueEntries
        .where((entry) => _sameCalendarDate(entry.paidAt, today))
        .toList();
    final todayIncome = todayRevenue.fold<int>(
      0,
      (sum, entry) => sum + entry.amount,
    );
    final totalPaid = (customerView ? orders : dashboardOrders).fold<int>(
      0,
      (sum, item) => sum + item.paid,
    );
    final visibleOrders = customerView ? orders : dashboardOrders;
    final totalBilled = visibleOrders.fold<int>(
      0,
      (sum, item) => sum + item.total,
    );
    final totalBalance = visibleOrders.fold<int>(
      0,
      (sum, item) => sum + item.balance,
    );
    final active = dashboardOrders
        .where(
          (item) =>
              !_isFinalStatus(item.status) && !_isReadyStatus(item.status),
        )
        .length;
    final ready = dashboardOrders
        .where((item) => _isReadyStatus(item.status))
        .length;
    final readyForPickup =
        (customerView ? orders : dashboardOrders)
            .where((item) => _isReadyStatus(item.status))
            .toList()
          ..sort(
            (a, b) => (b.readyAt ?? b.receivedAt).compareTo(
              a.readyAt ?? a.receivedAt,
            ),
          );
    final picked = dashboardOrders
        .where((item) => _isFinalStatus(item.status))
        .length;
    final unpaidOrders = dashboardOrders.where((item) => !item.isPaid).toList();
    final dailyIncome = List<int>.generate(7, (index) {
      final date = _calendarDate(today).subtract(Duration(days: 6 - index));
      return revenueEntries
          .where((entry) => _sameCalendarDate(entry.paidAt, date))
          .fold<int>(0, (sum, entry) => sum + entry.amount);
    });
    return _PageContent(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _PageHeading(
            title: customerView ? 'Halo, $customerName 👋' : 'Selamat pagi ☀️',
            subtitle: customerView
                ? 'Pantau progres dan pembayaran pesanan laundry Anda.'
                : 'Berikut ringkasan operasional laundry Anda hari ini.',
            trailing: customerView
                ? IconButton(
                    tooltip: 'Logout',
                    onPressed: () => _confirmLogout(context, onLogout),
                    icon: const Icon(Icons.logout_rounded, color: muted),
                  )
                : onNewOrder == null
                ? null
                : ElevatedButton.icon(
                    onPressed: onNewOrder,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Transaksi baru'),
                  ),
          ),
          const SizedBox(height: 22),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final columns = width > 1050
                  ? 4
                  : width > 600
                  ? 2
                  : 1;
              final gap = 14.0;
              final cardWidth = (width - gap * (columns - 1)) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  SizedBox(
                    width: cardWidth,
                    child: _StatCard(
                      label: customerView
                          ? 'Pesanan diproses'
                          : 'Total pesanan',
                      value: customerView
                          ? '$customerProcessing'
                          : '${dashboardOrders.length}',
                      icon: Icons.receipt_long_rounded,
                      color: const Color(0xFF3986E8),
                      note: customerView
                          ? 'Sedang dikerjakan laundry'
                          : 'Semua transaksi',
                    ),
                  ),
                  SizedBox(
                    width: cardWidth,
                    child: _StatCard(
                      label: customerView
                          ? 'Pesanan selesai'
                          : 'Sedang diproses',
                      value: customerView ? '$ready' : '$active',
                      icon: Icons.local_laundry_service_rounded,
                      color: const Color(0xFFE39C36),
                      note: customerView
                          ? 'Pesanan siap dipanggil'
                          : 'Sedang diproses',
                    ),
                  ),
                  SizedBox(
                    width: cardWidth,
                    child: _StatCard(
                      label: 'Sudah diterima',
                      value: customerView ? '$customerCompleted' : '$picked',
                      icon: Icons.check_circle_outline_rounded,
                      color: const Color(0xFF35A77A),
                      note: customerView
                          ? 'Sudah diambil pelanggan'
                          : '$picked pesanan selesai',
                    ),
                  ),
                  SizedBox(
                    width: cardWidth,
                    child: _StatCard(
                      label: customerView
                          ? 'Total pembayaran'
                          : 'Pendapatan hari ini',
                      value: formatRupiah(
                        customerView ? totalPaid : todayIncome,
                      ),
                      icon: Icons.account_balance_wallet_outlined,
                      color: const Color(0xFF8064D8),
                      note: customerView
                          ? 'Pembayaran yang sudah diverifikasi'
                          : '${todayRevenue.length} pembayaran hari ini',
                    ),
                  ),
                ],
              );
            },
          ),
          if (customerView) ...[
            const SizedBox(height: 18),
            _Panel(
              title: 'Ringkasan pembayaran',
              subtitle: 'Total tagihan dan status pembayaran pesanan Anda.',
              child: Column(
                children: [
                  _SummaryLine(
                    label: 'Total tagihan',
                    value: formatRupiah(totalBilled),
                    icon: Icons.receipt_long_outlined,
                  ),
                  const Divider(height: 22),
                  _SummaryLine(
                    label: 'Sudah dibayar',
                    value: formatRupiah(totalPaid),
                    icon: Icons.check_circle_outline,
                  ),
                  const Divider(height: 22),
                  _SummaryLine(
                    label: 'Sisa tagihan',
                    value: formatRupiah(totalBalance),
                    icon: Icons.pending_actions,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            _Panel(
              title: 'Pesanan siap diambil / diantar',
              subtitle:
                  '${readyForPickup.length} pesanan siap diambil atau diantar',
              child: readyForPickup.isEmpty
                  ? _ReadyPickupEmptyState(onNewOrder: onNewOrder)
                  : Column(
                      children: readyForPickup
                          .map(
                            (order) => Padding(
                              padding: const EdgeInsets.only(bottom: 9),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _OrderSummaryRow(order: order),
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      left: 61,
                                      top: 6,
                                    ),
                                    child: Text(
                                      order.readyAt == null
                                          ? 'Silakan hubungi laundry untuk '
                                                'mengetahui waktu siap.'
                                          : 'Selesai sejak '
                                                '${formatDateTime(order.readyAt!)}',
                                      style: const TextStyle(
                                        color: muted,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                          .toList(),
                    ),
            ),
          ],
          if (!customerView) ...[
            const SizedBox(height: 18),
            LayoutBuilder(
              builder: (context, constraints) {
                final chart = _Panel(
                  title: 'Pendapatan harian',
                  subtitle: 'Pembayaran tercatat dalam 7 hari terakhir',
                  trailing: const _PeriodPill(label: '7 hari'),
                  child: _WeeklyChart(values: dailyIncome),
                );
                final services = _Panel(
                  title: 'Ringkasan usaha',
                  subtitle: 'Data pelanggan & pembayaran',
                  child: Column(
                    children: [
                      _SummaryLine(
                        label: 'Jumlah pelanggan',
                        value: '${data.customers.length} pelanggan',
                        icon: Icons.people_outline_rounded,
                      ),
                      const Divider(height: 24),
                      _SummaryLine(
                        label: 'Total tagihan',
                        value: formatRupiah(totalBilled),
                        icon: Icons.receipt_long_outlined,
                      ),
                      const Divider(height: 24),
                      _SummaryLine(
                        label: 'Sudah dibayar',
                        value: formatRupiah(totalPaid),
                        icon: Icons.check_circle_outline,
                      ),
                      const Divider(height: 24),
                      _SummaryLine(
                        label: 'Belum lunas',
                        value: '${unpaidOrders.length} transaksi',
                        icon: Icons.pending_actions_rounded,
                      ),
                      const Divider(height: 24),
                      _SummaryLine(
                        label: 'Total tagihan tersisa',
                        value: formatRupiah(
                          unpaidOrders.fold<int>(
                            0,
                            (sum, item) => sum + item.balance,
                          ),
                        ),
                        icon: Icons.payments_outlined,
                      ),
                      const SizedBox(height: 20),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: paleBlue,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Text(
                          'Tips: perbarui status pesanan agar pelanggan tahu '
                          'kapan cucian siap diambil atau diantar.',
                          style: TextStyle(
                            color: Color(0xFF456383),
                            fontSize: 12,
                            height: 1.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
                if (constraints.maxWidth < 940) {
                  return Column(
                    children: [chart, const SizedBox(height: 16), services],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: chart),
                    const SizedBox(width: 16),
                    Expanded(flex: 2, child: services),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _ReadyPickupEmptyState extends StatelessWidget {
  const _ReadyPickupEmptyState({required this.onNewOrder});

  final VoidCallback? onNewOrder;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: const Color(0xFFF7FAFE),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0xFFEAF0F6)),
    ),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 560;
        final content = Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: paleBlue,
                borderRadius: BorderRadius.circular(13),
              ),
              child: const Icon(
                Icons.inventory_2_outlined,
                color: blue,
                size: 23,
              ),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Belum ada cucian yang siap diambil atau diantar',
                    style: TextStyle(
                      color: navy,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 5),
                  const Text(
                    'Progres pesanan akan muncul di sini setelah admin '
                    'menyelesaikan proses laundry.',
                    style: TextStyle(color: muted, fontSize: 12, height: 1.5),
                  ),
                  const SizedBox(height: 12),
                  const Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _ProgressHint(label: 'Pesanan diproses'),
                      _ProgressHint(label: 'Selesai'),
                      _ProgressHint(label: 'Sudah diterima'),
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
        if (compact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              content,
              if (onNewOrder != null) ...[
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: onNewOrder,
                  icon: const Icon(Icons.add_shopping_cart_outlined, size: 17),
                  label: const Text('Transaksi baru'),
                ),
              ],
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: content),
            if (onNewOrder != null) ...[
              const SizedBox(width: 16),
              OutlinedButton.icon(
                onPressed: onNewOrder,
                icon: const Icon(Icons.add_shopping_cart_outlined, size: 17),
                label: const Text('Transaksi baru'),
              ),
            ],
          ],
        );
      },
    ),
  );
}

class _ProgressHint extends StatelessWidget {
  const _ProgressHint({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0xFFE4ECF5)),
    ),
    child: Text(
      label,
      style: const TextStyle(
        color: Color(0xFF52657D),
        fontSize: 10,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

Future<void> _decideOrder(
  BuildContext context,
  LaundryOrder order, {
  required bool accept,
  required Future<bool> Function(LaundryOrder) onUpdateOrder,
}) async {
  final action = accept ? 'Terima' : 'Tolak';
  final confirmed =
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('$action pesanan?'),
          content: Text(
            accept
                ? 'Pesanan ${order.id} akan diterima dan masuk ke antrean laundry.'
                : 'Pesanan ${order.id} akan ditolak dan pelanggan dapat '
                      'melihat status penolakan ini.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text('$action pesanan'),
            ),
          ],
        ),
      ) ??
      false;
  if (!confirmed) return;
  final saved = await onUpdateOrder(
    order.copyWith(status: accept ? 'Pesanan Diterima' : 'Ditolak'),
  );
  if (!saved || !context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        accept
            ? 'Pesanan ${order.id} berhasil diterima.'
            : 'Pesanan ${order.id} berhasil ditolak.',
      ),
    ),
  );
}

class _PageContent extends StatelessWidget {
  const _PageContent({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(24),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1420),
        child: child,
      ),
    ),
  );
}

class _PageHeading extends StatelessWidget {
  const _PageHeading({
    required this.title,
    required this.subtitle,
    this.trailing,
  });
  final String title;
  final String subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final titleContent = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: navy,
              fontSize: 23,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            subtitle,
            style: const TextStyle(color: muted, fontSize: 13, height: 1.4),
          ),
        ],
      );
      if (trailing == null) return titleContent;
      if (constraints.maxWidth < 500) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [titleContent, const SizedBox(height: 15), trailing!],
        );
      }
      return Row(
        children: [
          Expanded(child: titleContent),
          trailing!,
        ],
      );
    },
  );
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    required this.note,
  });
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final String note;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(15),
      border: Border.all(color: const Color(0xFFEAF0F6)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  color: muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, size: 18, color: color),
            ),
          ],
        ),
        const SizedBox(height: 13),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: const TextStyle(
              color: navy,
              fontSize: 24,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: 5),
        Text(note, style: const TextStyle(color: muted, fontSize: 11)),
      ],
    ),
  );
}

class _Panel extends StatelessWidget {
  const _Panel({
    required this.title,
    required this.subtitle,
    required this.child,
    this.trailing,
  });
  final String title;
  final String subtitle;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(19),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(15),
      border: Border.all(color: const Color(0xFFEAF0F6)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: navy,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: const TextStyle(color: muted, fontSize: 11),
                  ),
                ],
              ),
            ),
            ?trailing,
          ],
        ),
        const SizedBox(height: 18),
        child,
      ],
    ),
  );
}

class _WeeklyChart extends StatelessWidget {
  const _WeeklyChart({required this.values});
  final List<int> values;

  @override
  Widget build(BuildContext context) {
    final maxValue = values.fold<int>(
      0,
      (max, value) => value > max ? value : max,
    );
    return SizedBox(
      height: 190,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: List.generate(values.length, (index) {
          final day = DateTime.now().subtract(Duration(days: 6 - index));
          final height = maxValue == 0 ? 5.0 : 125.0 * values[index] / maxValue;
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    values[index] == 0 ? '—' : compactRupiah(values[index]),
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: const TextStyle(color: muted, fontSize: 9),
                  ),
                  const SizedBox(height: 7),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 350),
                    width: 25,
                    height: height,
                    decoration: BoxDecoration(
                      color: index == values.length - 1
                          ? blue
                          : const Color(0xFFBBD8FC),
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(6),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    const ['S', 'S', 'R', 'K', 'J', 'S', 'M'][day.weekday - 1],
                    style: const TextStyle(color: muted, fontSize: 10),
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }
}

class _PeriodPill extends StatelessWidget {
  const _PeriodPill({required this.label});
  final String label;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: const Color(0xFFF2F6FB),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      label,
      style: const TextStyle(color: Color(0xFF62748A), fontSize: 10),
    ),
  );
}

class _SummaryLine extends StatelessWidget {
  const _SummaryLine({
    required this.label,
    required this.value,
    required this.icon,
  });
  final String label;
  final String value;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 18, color: blue),
      const SizedBox(width: 10),
      Expanded(
        flex: 2,
        child: Text(label, style: const TextStyle(color: muted, fontSize: 12)),
      ),
      Expanded(
        flex: 3,
        child: Text(
          value,
          textAlign: TextAlign.right,
          style: const TextStyle(
            color: navy,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    ],
  );
}

class _OrderSummaryRow extends StatelessWidget {
  const _OrderSummaryRow({required this.order});
  final LaundryOrder order;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
    decoration: BoxDecoration(
      color: const Color(0xFFFAFBFD),
      borderRadius: BorderRadius.circular(11),
    ),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final summary = Row(
          children: [
            Container(
              width: 37,
              height: 37,
              decoration: BoxDecoration(
                color: paleBlue,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.local_mall_outlined,
                color: blue,
                size: 19,
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    order.customerName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: ink,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '${order.id} · ${order.serviceName}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: muted, fontSize: 10),
                  ),
                ],
              ),
            ),
          ],
        );
        final statusAndTotal = Row(
          children: [
            _StatusBadge(status: order.status),
            const Spacer(),
            Text(
              formatRupiah(order.total),
              style: const TextStyle(
                color: navy,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        );
        if (constraints.maxWidth < 460) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [summary, const SizedBox(height: 8), statusAndTotal],
          );
        }
        return Row(
          children: [
            Expanded(child: summary),
            const SizedBox(width: 8),
            _StatusBadge(status: order.status),
            const SizedBox(width: 12),
            Text(
              formatRupiah(order.total),
              style: const TextStyle(
                color: navy,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        );
      },
    ),
  );
}

class _OrdersPage extends StatefulWidget {
  const _OrdersPage({
    required this.data,
    required this.onNewOrder,
    required this.onUpdateOrder,
    required this.onPayment,
    required this.onNotice,
    required this.historyMode,
    required this.customerView,
  });
  final LaundryData data;
  final VoidCallback onNewOrder;
  final Future<bool> Function(LaundryOrder) onUpdateOrder;
  final ValueChanged<LaundryOrder> onPayment;
  final ValueChanged<String> onNotice;
  final bool historyMode;
  final bool customerView;

  @override
  State<_OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends State<_OrdersPage> {
  final _search = TextEditingController();
  String _statusFilter = 'Semua status';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.toLowerCase();
    final sourceOrders = widget.historyMode
        ? widget.data.orders.where(_isCompletedOrder)
        : widget.data.orders;
    final orders =
        sourceOrders.where((item) {
          final matchesQuery =
              item.customerName.toLowerCase().contains(query) ||
              item.id.toLowerCase().contains(query) ||
              item.phone.toLowerCase().contains(query);
          return matchesQuery &&
              (_statusFilter == 'Semua status' || item.status == _statusFilter);
        }).toList()..sort((a, b) {
          final aDate = widget.historyMode
              ? (a.pickedAt ?? a.receivedAt)
              : a.receivedAt;
          final bDate = widget.historyMode
              ? (b.pickedAt ?? b.receivedAt)
              : b.receivedAt;
          return bDate.compareTo(aDate);
        });
    final statusOptions = ['Semua status', ...allOrderStatuses];
    final title = widget.customerView
        ? 'Pesanan saya'
        : widget.historyMode
        ? 'Riwayat transaksi'
        : 'Daftar Pesanan';
    return _PageContent(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _PageHeading(
            title: title,
            subtitle: widget.customerView
                ? 'Lihat status pesanan dan konfirmasi setelah mengambilnya.'
                : widget.historyMode
                ? 'Daftar transaksi dan pesanan yang sudah selesai.'
                : 'Kelola seluruh pesanan dan perbarui status pengerjaan.',
            trailing: widget.customerView || widget.historyMode
                ? null
                : ElevatedButton.icon(
                    onPressed: widget.onNewOrder,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Transaksi baru'),
                  ),
          ),
          const SizedBox(height: 20),
          _Panel(
            title: widget.historyMode ? 'Transaksi selesai' : 'Daftar pesanan',
            subtitle: '${orders.length} transaksi ditemukan',
            child: Column(
              children: [
                if (!widget.customerView && widget.historyMode)
                  TextField(
                    controller: _search,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      hintText: 'Cari nama, nomor nota, atau telepon',
                      prefixIcon: Icon(Icons.search_rounded),
                      isDense: true,
                    ),
                  )
                else if (!widget.customerView) ...[
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final searchField = TextField(
                        controller: _search,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          hintText: 'Cari nama, nomor nota, atau telepon',
                          prefixIcon: Icon(Icons.search_rounded),
                          isDense: true,
                        ),
                      );
                      final dropdown = DropdownButtonFormField<String>(
                        initialValue: _statusFilter,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Status',
                          isDense: true,
                        ),
                        items: statusOptions
                            .map(
                              (status) => DropdownMenuItem(
                                value: status,
                                child: Text(
                                  status == 'Menunggu Konfirmasi'
                                      ? 'Menunggu admin'
                                      : status,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (value) => setState(
                          () => _statusFilter = value ?? 'Semua status',
                        ),
                      );
                      if (constraints.maxWidth < 680) {
                        return Column(
                          children: [
                            searchField,
                            const SizedBox(height: 10),
                            dropdown,
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(flex: 3, child: searchField),
                          const SizedBox(width: 12),
                          SizedBox(width: 210, child: dropdown),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                ],
                if (orders.isEmpty)
                  _EmptyState(
                    icon: Icons.search_off_rounded,
                    message: widget.historyMode
                        ? 'Belum ada transaksi yang selesai.'
                        : 'Tidak ada transaksi yang cocok.',
                  )
                else
                  Column(
                    children: orders
                        .map(
                          (order) => Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _OrderCard(
                              order: order,
                              estimatedCompletion: _estimatedCompletionDate(
                                order,
                                widget.data.services,
                              ),
                              readOnly: widget.customerView,
                              historyMode: widget.historyMode,
                              canChangeStatus: !widget.historyMode,
                              onConfirmOrder: () =>
                                  _decideAdminOrder(order, accept: true),
                              onRejectOrder: () =>
                                  _decideAdminOrder(order, accept: false),
                              onConfirmPickup: () => _confirmPickup(order),
                              onSetWeight: () => _setWeight(order),
                              onConfirmCost: () async {
                                final saved = await widget.onUpdateOrder(
                                  order.copyWith(
                                    status: order.serviceName == 'Setrika Saja'
                                        ? 'Sedang Diproses'
                                        : 'Sedang Diproses',
                                  ),
                                );
                                if (saved) {
                                  widget.onNotice(
                                    'Biaya pesanan ${order.id} dikonfirmasi.',
                                  );
                                }
                              },
                              onStatusChanged: (status) async {
                                final saved = await widget.onUpdateOrder(
                                  order.copyWith(
                                    status: status,
                                    readyAt: status == 'Selesai'
                                        ? DateTime.now()
                                        : null,
                                    pickedAt: status == 'Selesai'
                                        ? DateTime.now()
                                        : null,
                                  ),
                                );
                                if (saved) {
                                  widget.onNotice(
                                    'Status pesanan ${order.id} diperbarui '
                                    'menjadi $status.',
                                  );
                                }
                              },
                              onPayment: () => widget.onPayment(order),
                              onReceipt: () =>
                                  _showReceipt(context, order, widget.data),
                              onPrintReceipt: () async {
                                try {
                                  await _printReceipt(order, widget.data);
                                } on PlatformException catch (error) {
                                  widget.onNotice(
                                    'Nota tidak dapat dicetak: '
                                    '${error.message ?? error.code}',
                                  );
                                }
                              },
                              onNotice: widget.onNotice,
                            ),
                          ),
                        )
                        .toList(),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _decideAdminOrder(LaundryOrder order, {required bool accept}) =>
      _decideOrder(
        context,
        order,
        accept: accept,
        onUpdateOrder: widget.onUpdateOrder,
      );

  Future<void> _confirmPickup(LaundryOrder order) async {
    final confirmed =
        await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Konfirmasi pengambilan?'),
            content: Text('Apakah Anda sudah mengambil pesanan ${order.id}?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Belum'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Ya, sudah diambil'),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) return;
    final saved = await widget.onUpdateOrder(
      order.copyWith(status: 'Selesai', pickedAt: DateTime.now()),
    );
    if (saved) {
      widget.onNotice('Pengambilan pesanan ${order.id} telah dikonfirmasi.');
    }
  }

  Future<void> _setWeight(LaundryOrder order) async {
    final service = widget.data.services.firstWhere(
      (item) => item.name == order.serviceName,
      orElse: () => widget.data.services.first,
    );
    final weight = TextEditingController(
      text: order.hasWeight ? order.quantity.toString() : '',
    );
    final deliveryFee = TextEditingController(
      text: order.deliveryFee.toString(),
    );
    final total = TextEditingController(
      text: order.total > 0 ? order.total.toString() : '',
    );
    final form = GlobalKey<FormState>();
    final result = await showDialog<(double, int, int)>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hasil Penimbangan'),
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Tarif ${service.name}: ${formatRupiah(service.price)} '
                '/ ${service.unit}',
                style: const TextStyle(color: muted, fontSize: 12),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: weight,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                decoration: const InputDecoration(
                  labelText: 'Berat aktual (kg)',
                  suffixText: 'kg',
                ),
                validator: (value) {
                  final parsed = double.tryParse(
                    (value ?? '').replaceAll(',', '.'),
                  );
                  return parsed == null || parsed <= 0
                      ? 'Masukkan berat lebih dari 0.'
                      : null;
                },
                onChanged: (value) {
                  final parsed = double.tryParse(value.replaceAll(',', '.'));
                  if (parsed != null && parsed > 0) {
                    final fee = int.tryParse(deliveryFee.text) ?? 0;
                    total.text = ((service.price * parsed).round() + fee)
                        .toString();
                  }
                },
              ),
              if (order.isHomeDelivery) ...[
                const SizedBox(height: 12),
                TextFormField(
                  controller: deliveryFee,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Biaya antar',
                    prefixText: 'Rp ',
                  ),
                  onChanged: (value) {
                    final parsed = double.tryParse(
                      weight.text.replaceAll(',', '.'),
                    );
                    if (parsed != null && parsed > 0) {
                      final fee = int.tryParse(value) ?? 0;
                      total.text = ((service.price * parsed).round() + fee)
                          .toString();
                    }
                  },
                ),
              ],
              const SizedBox(height: 12),
              TextFormField(
                controller: total,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Total Harga (Rp)',
                  prefixText: 'Rp ',
                ),
                validator: (value) {
                  final parsed = int.tryParse(value ?? '');
                  return parsed == null || parsed <= 0
                      ? 'Masukkan total harga lebih dari 0.'
                      : null;
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () {
              if (!form.currentState!.validate()) return;
              Navigator.pop(context, (
                double.parse(weight.text.replaceAll(',', '.')),
                int.tryParse(deliveryFee.text) ?? 0,
                int.parse(total.text),
              ));
            },
            child: const Text('Simpan Hasil Penimbangan'),
          ),
        ],
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 300));
    weight.dispose();
    deliveryFee.dispose();
    total.dispose();
    if (result == null) return;
    final (actualWeight, fee, calculatedTotal) = result;
    final saved = await widget.onUpdateOrder(
      order.copyWith(
        quantity: actualWeight,
        total: calculatedTotal,
        deliveryFee: fee,
        status: 'Menunggu Pembayaran',
      ),
    );
    if (saved) {
      widget.onNotice(
        'Berat dan biaya pesanan ${order.id} berhasil diperbarui.',
      );
    }
  }
}

class _OrdersAndCustomersPage extends StatelessWidget {
  const _OrdersAndCustomersPage({
    required this.data,
    required this.onNewOrder,
    required this.onUpdateOrder,
    required this.onPayment,
    required this.onNotice,
    required this.onAddCustomer,
    required this.onEditCustomer,
    required this.onDeleteCustomer,
  });

  final LaundryData data;
  final VoidCallback onNewOrder;
  final Future<bool> Function(LaundryOrder) onUpdateOrder;
  final ValueChanged<LaundryOrder> onPayment;
  final ValueChanged<String> onNotice;
  final VoidCallback onAddCustomer;
  final ValueChanged<LaundryCustomer> onEditCustomer;
  final ValueChanged<LaundryCustomer> onDeleteCustomer;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Column(
      children: [
        Material(
          color: Colors.white,
          child: TabBar(
            tabs: const [
              Tab(
                icon: Icon(Icons.receipt_long_outlined),
                text: 'Daftar Pesanan',
              ),
              Tab(
                icon: Icon(Icons.people_alt_outlined),
                text: 'Data Pelanggan',
              ),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            children: [
              _OrdersPage(
                data: data,
                onNewOrder: onNewOrder,
                onUpdateOrder: onUpdateOrder,
                onPayment: onPayment,
                onNotice: onNotice,
                historyMode: false,
                customerView: false,
              ),
              _CustomersPage(
                customers: data.customers,
                orders: data.orders,
                onAdd: onAddCustomer,
                onEdit: onEditCustomer,
                onDelete: onDeleteCustomer,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

const orderStatuses = [
  'Pesanan Diterima',
  'Menunggu Penimbangan',
  'Menunggu Pembayaran',
  'Sedang Diproses',
  'Selesai',
];

const allOrderStatuses = ['Menunggu Konfirmasi', ...orderStatuses, 'Ditolak'];

bool _isCompletedOrder(LaundryOrder order) => _isFinalStatus(order.status);

bool _isReadyStatus(String status) => status == 'Selesai';

bool _isFinalStatus(String status) => status == 'Selesai';

DateTime? _estimatedCompletionDate(
  LaundryOrder order,
  List<LaundryService> services,
) {
  for (final service in services) {
    if (service.name != order.serviceName) continue;
    final match = RegExp(
      r'^\s*(\d+)\s*(hari|jam|menit)\b',
      caseSensitive: false,
    ).firstMatch(service.duration);
    if (match == null) return null;
    final amount = int.tryParse(match.group(1)!);
    if (amount == null) return null;
    switch (match.group(2)!.toLowerCase()) {
      case 'hari':
        return order.receivedAt.add(Duration(days: amount));
      case 'jam':
        return order.receivedAt.add(Duration(hours: amount));
      case 'menit':
        return order.receivedAt.add(Duration(minutes: amount));
    }
  }
  return null;
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({
    required this.order,
    required this.estimatedCompletion,
    required this.readOnly,
    required this.historyMode,
    required this.canChangeStatus,
    required this.onConfirmOrder,
    required this.onRejectOrder,
    required this.onConfirmPickup,
    required this.onSetWeight,
    required this.onConfirmCost,
    required this.onStatusChanged,
    required this.onPayment,
    required this.onReceipt,
    required this.onPrintReceipt,
    required this.onNotice,
  });
  final LaundryOrder order;
  final DateTime? estimatedCompletion;
  final bool readOnly;
  final bool historyMode;
  final bool canChangeStatus;
  final VoidCallback onConfirmOrder;
  final VoidCallback onRejectOrder;
  final VoidCallback onConfirmPickup;
  final VoidCallback onSetWeight;
  final VoidCallback onConfirmCost;
  final ValueChanged<String> onStatusChanged;
  final VoidCallback onPayment;
  final VoidCallback onReceipt;
  final VoidCallback onPrintReceipt;
  final ValueChanged<String> onNotice;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFFFCFDFE),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0xFFEAF0F6)),
    ),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final pickupInfo = !readOnly
            ? null
            : order.status == 'Selesai' && order.readyAt != null
            ? 'Selesai sejak ${formatDateTime(order.readyAt!)}'
            : _isFinalStatus(order.status) && order.pickedAt != null
            ? 'Diterima pelanggan pada ${formatDateTime(order.pickedAt!)}'
            : null;
        final paymentStatusLabel = switch (order.paymentStatus) {
          'Pembayaran Berhasil' => 'Pembayaran Berhasil',
          'Menunggu Verifikasi' => 'Menunggu verifikasi',
          'Menunggu Pembayaran' => 'Menunggu pembayaran',
          'Pembayaran Ditolak' => 'Pembayaran ditolak',
          _ => 'Menunggu pembayaran',
        };
        final details = Row(
          children: [
            Container(
              width: 39,
              height: 39,
              decoration: BoxDecoration(
                color: paleBlue,
                borderRadius: BorderRadius.circular(11),
              ),
              child: const Icon(
                Icons.local_laundry_service_outlined,
                color: blue,
                size: 20,
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    order.customerName,
                    style: const TextStyle(
                      color: navy,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${order.id} · ${order.serviceName}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: muted, fontSize: 10),
                  ),
                  if (order.hasWeight)
                    Text(
                      '${formatQuantity(order.quantity)} ${order.unit}',
                      style: const TextStyle(color: muted, fontSize: 10),
                    )
                  else
                    const Text(
                      'Berat belum ditimbang',
                      style: TextStyle(color: muted, fontSize: 10),
                    ),
                  if (readOnly) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Tanggal masuk: ${formatDate(order.receivedAt)}',
                      style: const TextStyle(color: muted, fontSize: 10),
                    ),
                    Text(
                      'Estimasi selesai: ${estimatedCompletion == null ? 'Belum tersedia' : formatDate(estimatedCompletion!)}',
                      style: const TextStyle(color: muted, fontSize: 10),
                    ),
                    if (order.handoverDate != null)
                      Text(
                        'Tanggal penyerahan: ${formatDate(order.handoverDate!)}',
                        style: const TextStyle(color: muted, fontSize: 10),
                      ),
                    Text(
                      'Metode pembayaran: ${order.paymentMethod}',
                      style: TextStyle(
                        color: muted,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Penyerahan: ${order.handoverMethod}',
                      style: const TextStyle(color: muted, fontSize: 10),
                    ),
                    Text(
                      'Penerimaan: ${order.receiptMethod}',
                      style: const TextStyle(color: muted, fontSize: 10),
                    ),
                    if (order.hasWeight)
                      Text(
                        'Berat dan total harga telah tersedia.',
                        style: const TextStyle(
                          color: Color(0xFF25845C),
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ] else ...[
                    const SizedBox(height: 3),
                    Text(
                      'Telepon: ${order.phone}',
                      style: const TextStyle(color: muted, fontSize: 10),
                    ),
                    Text(
                      'Masuk: ${formatDate(order.receivedAt)}',
                      style: const TextStyle(color: muted, fontSize: 10),
                    ),
                    if (historyMode)
                      Text(
                        'Selesai: ${order.pickedAt == null ? 'Belum tercatat' : formatDate(order.pickedAt!)}',
                        style: const TextStyle(color: muted, fontSize: 10),
                      ),
                    const SizedBox(height: 3),
                    Text(
                      'Estimasi selesai: ${estimatedCompletion == null ? 'Belum tersedia' : formatDate(estimatedCompletion!)}',
                      style: const TextStyle(color: muted, fontSize: 10),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Penyerahan: ${order.handoverMethod}',
                      style: const TextStyle(color: muted, fontSize: 10),
                    ),
                    Text(
                      'Metode pembayaran: ${order.paymentMethod.isEmpty ? 'Belum dipilih' : order.paymentMethod}',
                      style: const TextStyle(color: muted, fontSize: 10),
                    ),
                    if (order.isPickupHandover)
                      Text(
                        'Alamat penjemputan: ${order.effectivePickupAddress}',
                        style: const TextStyle(color: muted, fontSize: 10),
                      ),
                    if (order.isPickupHandover && order.pickupNotes.isNotEmpty)
                      Text(
                        'Catatan lokasi: ${order.pickupNotes}',
                        style: const TextStyle(color: muted, fontSize: 10),
                      ),
                    Text(
                      'Penerimaan: ${order.receiptMethod}',
                      style: const TextStyle(color: muted, fontSize: 10),
                    ),
                    if (order.isHomeDelivery)
                      Text(
                        'Alamat pengantaran: ${order.effectiveDeliveryAddress}',
                        style: const TextStyle(color: muted, fontSize: 10),
                      ),
                    if (order.isHomeDelivery &&
                        order.deliveryRecipientName.isNotEmpty)
                      Text(
                        'Penerima: ${order.deliveryRecipientName}'
                        '${order.deliveryPhone.isEmpty ? '' : ' · ${order.deliveryPhone}'}',
                        style: const TextStyle(color: muted, fontSize: 10),
                      ),
                    if (order.isHomeDelivery)
                      Text(
                        'Biaya antar: ${order.deliveryFee == 0 ? 'Gratis' : formatRupiah(order.deliveryFee)}',
                        style: const TextStyle(color: muted, fontSize: 10),
                      ),
                  ],
                  if (pickupInfo != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      pickupInfo,
                      style: const TextStyle(
                        color: Color(0xFF25845C),
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: readOnly && constraints.maxWidth < 500 ? 112 : null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    order.hasWeight
                        ? formatRupiah(order.total)
                        : 'Menunggu Penimbangan',
                    style: const TextStyle(
                      color: navy,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    readOnly
                        ? 'Status pembayaran: $paymentStatusLabel'
                        : paymentStatusLabel,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      color: switch (order.paymentStatus) {
                        'Pembayaran Berhasil' => const Color(0xFF26936B),
                        'Pembayaran Ditolak' => Colors.redAccent,
                        'Menunggu Verifikasi' => const Color(0xFFD08A25),
                        _ => muted,
                      },
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );

        final actions = Wrap(
          spacing: 7,
          runSpacing: 7,
          alignment: WrapAlignment.end,
          children: [
            if (!readOnly &&
                canChangeStatus &&
                order.status == 'Menunggu Konfirmasi') ...[
              FilledButton.icon(
                onPressed: onConfirmOrder,
                icon: const Icon(Icons.check_circle_outline, size: 16),
                label: const Text('Terima pesanan'),
              ),
              OutlinedButton.icon(
                onPressed: onRejectOrder,
                icon: const Icon(Icons.close_rounded, size: 16),
                label: const Text('Tolak pesanan'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.redAccent,
                ),
              ),
            ] else if (!readOnly &&
                canChangeStatus &&
                order.status != 'Ditolak')
              SizedBox(
                width: 177,
                child: DropdownButtonFormField<String>(
                  initialValue: order.status,
                  isExpanded: true,
                  isDense: true,
                  decoration: const InputDecoration(
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                  ),
                  items: orderStatuses
                      .map(
                        (status) => DropdownMenuItem(
                          value: status,
                          child: Text(
                            status,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (status) {
                    if (status != null) onStatusChanged(status);
                  },
                ),
              ),
            if (!readOnly &&
                canChangeStatus &&
                (order.status == 'Pesanan Diterima' ||
                    order.status == 'Menunggu Penimbangan'))
              OutlinedButton.icon(
                onPressed: onSetWeight,
                icon: const Icon(Icons.scale_outlined, size: 16),
                label: const Text('Simpan Hasil Penimbangan'),
              ),
            if (order.isFinalReceiptEligible) ...[
              OutlinedButton.icon(
                onPressed: onReceipt,
                icon: const Icon(Icons.receipt_outlined, size: 16),
                label: const Text('Lihat Nota'),
              ),
              ElevatedButton.icon(
                onPressed: onPrintReceipt,
                icon: const Icon(Icons.print_outlined, size: 16),
                label: const Text('Cetak Nota'),
              ),
            ],
            if (readOnly &&
                order.hasWeight &&
                !order.isPaid &&
                order.paymentStatus != 'Menunggu Verifikasi')
              ElevatedButton.icon(
                onPressed: onPayment,
                icon: const Icon(Icons.payments_outlined, size: 16),
                label: const Text('Bayar'),
              ),
          ],
        );

        if (readOnly || constraints.maxWidth < 900) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              details,
              const SizedBox(height: 12),
              _StatusBadge(status: order.status),
              if (readOnly) ...[
                const SizedBox(height: 12),
                _OrderProgress(order: order),
              ],
              const SizedBox(height: 9),
              actions,
            ],
          );
        }
        return Row(
          children: [
            Expanded(flex: 5, child: details),
            const SizedBox(width: 15),
            _StatusBadge(status: order.status),
            const SizedBox(width: 13),
            actions,
          ],
        );
      },
    ),
  );
}

class _OrderProgress extends StatelessWidget {
  const _OrderProgress({required this.order});

  final LaundryOrder order;

  @override
  Widget build(BuildContext context) {
    final status = order.status;
    if (status == 'Menunggu Konfirmasi' || status == 'Ditolak') {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: status == 'Ditolak'
              ? const Color(0xFFFFF1F0)
              : const Color(0xFFFFF8E8),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          status == 'Ditolak'
              ? 'Pesanan ditolak oleh admin. Silakan hubungi laundry untuk '
                    'informasi lebih lanjut.'
              : 'Pesanan sedang menunggu konfirmasi admin sebelum mulai '
                    'diproses.',
          style: const TextStyle(color: ink, fontSize: 11, height: 1.5),
        ),
      );
    }

    final statuses = <String>[
      'Pesanan Diterima',
      'Menunggu Penimbangan',
      'Menunggu Pembayaran',
      'Sedang Diproses',
      'Selesai',
    ];
    final activeStep = statuses.indexOf(status);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: List.generate(statuses.length, (index) {
          final complete = index <= activeStep;
          final current = index == activeStep;
          final color = complete ? blue : const Color(0xFFB8C5D4);
          return SizedBox(
            width: 116,
            child: Row(
              children: [
                SizedBox(
                  width: 92,
                  child: Column(
                    children: [
                      Container(
                        width: 27,
                        height: 27,
                        decoration: BoxDecoration(
                          color: complete ? blue : Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(color: color, width: 1.5),
                        ),
                        child: Icon(
                          index < activeStep
                              ? Icons.check_rounded
                              : Icons.circle,
                          size: index < activeStep ? 15 : 8,
                          color: complete ? Colors.white : color,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        statuses[index],
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        style: TextStyle(
                          color: current ? navy : muted,
                          fontSize: 10,
                          height: 1.25,
                          fontWeight: current
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                if (index < statuses.length - 1)
                  Expanded(
                    child: Container(
                      height: 2,
                      margin: const EdgeInsets.only(bottom: 20),
                      color: index < activeStep
                          ? blue
                          : const Color(0xFFE1E7EF),
                    ),
                  ),
              ],
            ),
          );
        }),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});
  final String status;

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = switch (status) {
      'Ditolak' => (const Color(0xFFFFE7E7), const Color(0xFFB42318)),
      'Menunggu Konfirmasi' => (
        const Color(0xFFFFF3D9),
        const Color(0xFF9A6A13),
      ),
      'Pesanan Diterima' ||
      'Menunggu Penimbangan' ||
      'Menunggu Pembayaran' ||
      'Sedang Diproses' => (const Color(0xFFFFF3D9), const Color(0xFF9A6A13)),
      'Selesai' => (const Color(0xFFE9EDF2), const Color(0xFF64748B)),
      _ => (const Color(0xFFE9EDF2), const Color(0xFF64748B)),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        status,
        maxLines: 1,
        style: TextStyle(
          color: foreground,
          fontSize: 10,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _CustomersPage extends StatefulWidget {
  const _CustomersPage({
    required this.customers,
    required this.orders,
    required this.onAdd,
    required this.onEdit,
    required this.onDelete,
  });
  final List<LaundryCustomer> customers;
  final List<LaundryOrder> orders;
  final VoidCallback onAdd;
  final ValueChanged<LaundryCustomer> onEdit;
  final ValueChanged<LaundryCustomer> onDelete;

  @override
  State<_CustomersPage> createState() => _CustomersPageState();
}

class _CustomersPageState extends State<_CustomersPage> {
  final _search = TextEditingController();
  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.toLowerCase();
    final customers = widget.customers
        .where(
          (customer) =>
              customer.name.toLowerCase().contains(query) ||
              customer.phone.toLowerCase().contains(query) ||
              customer.id.toLowerCase().contains(query),
        )
        .toList();
    return _PageContent(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _PageHeading(
            title: 'Data pelanggan',
            subtitle: 'Kelola profil dan informasi kontak pelanggan.',
            trailing: ElevatedButton.icon(
              onPressed: widget.onAdd,
              icon: const Icon(Icons.person_add_alt_1, size: 17),
              label: const Text('Tambah pelanggan'),
            ),
          ),
          const SizedBox(height: 20),
          _Panel(
            title: 'Daftar pelanggan',
            subtitle: '${customers.length} pelanggan terdaftar',
            child: Column(
              children: [
                TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    hintText: 'Cari nama, ID, atau nomor telepon',
                    prefixIcon: Icon(Icons.search),
                  ),
                ),
                const SizedBox(height: 14),
                if (customers.isEmpty)
                  const _EmptyState(
                    icon: Icons.people_outline,
                    message: 'Pelanggan tidak ditemukan.',
                  )
                else
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final columns = constraints.maxWidth > 950
                          ? 3
                          : constraints.maxWidth > 570
                          ? 2
                          : 1;
                      final gap = 12.0;
                      final width =
                          (constraints.maxWidth - gap * (columns - 1)) /
                          columns;
                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: customers
                            .map(
                              (customer) => SizedBox(
                                width: width,
                                child: _CustomerCard(
                                  customer: customer,
                                  orderCount: widget.orders
                                      .where(
                                        (order) =>
                                            order.customerId == customer.id,
                                      )
                                      .length,
                                  onDetails: () =>
                                      _showCustomerDetails(context, customer),
                                  onEdit: () => widget.onEdit(customer),
                                  onDelete: () => widget.onDelete(customer),
                                ),
                              ),
                            )
                            .toList(),
                      );
                    },
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showCustomerDetails(BuildContext context, LaundryCustomer customer) {
    final customerOrders =
        widget.orders.where((order) => order.customerId == customer.id).toList()
          ..sort((a, b) => b.receivedAt.compareTo(a.receivedAt));
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Detail pelanggan'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ReceiptLine(label: 'ID pelanggan', value: customer.id),
                _ReceiptLine(label: 'Nama', value: customer.name),
                _ReceiptLine(label: 'Nomor telepon', value: customer.phone),
                _ReceiptLine(
                  label: 'Alamat',
                  value: customer.address.isEmpty
                      ? 'Belum diisi'
                      : customer.address,
                ),
                _ReceiptLine(
                  label: 'Jumlah pesanan',
                  value: '${customerOrders.length}',
                  bold: true,
                ),
                const Divider(height: 22),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Riwayat pesanan',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                const SizedBox(height: 8),
                if (customerOrders.isEmpty)
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Belum ada pesanan.'),
                  )
                else
                  ...customerOrders.map(
                    (order) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('${order.id} · ${order.serviceName}'),
                      subtitle: Text(
                        '${formatDate(order.receivedAt)} · ${order.status}',
                      ),
                      trailing: Text(formatRupiah(order.total)),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Tutup'),
          ),
        ],
      ),
    );
  }
}

class _CustomerCard extends StatelessWidget {
  const _CustomerCard({
    required this.customer,
    required this.orderCount,
    required this.onDetails,
    required this.onEdit,
    required this.onDelete,
  });
  final LaundryCustomer customer;
  final int orderCount;
  final VoidCallback onDetails;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      color: const Color(0xFFFCFDFE),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0xFFEAF0F6)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            CircleAvatar(
              backgroundColor: paleBlue,
              foregroundColor: blue,
              child: Text(customer.name.substring(0, 1).toUpperCase()),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    customer.name,
                    style: const TextStyle(
                      color: navy,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    customer.id,
                    style: const TextStyle(color: muted, fontSize: 11),
                  ),
                ],
              ),
            ),
            PopupMenuButton<String>(
              onSelected: (action) {
                switch (action) {
                  case 'details':
                    onDetails();
                    return;
                  case 'edit':
                    onEdit();
                    return;
                  case 'delete':
                    onDelete();
                    return;
                }
              },
              itemBuilder: (context) => const [
                PopupMenuItem(value: 'details', child: Text('Detail')),
                PopupMenuItem(value: 'edit', child: Text('Ubah')),
                PopupMenuItem(value: 'delete', child: Text('Hapus')),
              ],
            ),
          ],
        ),
        const SizedBox(height: 15),
        _ContactLine(icon: Icons.phone_outlined, text: customer.phone),
        const SizedBox(height: 7),
        _ContactLine(
          icon: Icons.location_on_outlined,
          text: customer.address.isEmpty
              ? 'Alamat belum diisi'
              : customer.address,
        ),
        const SizedBox(height: 7),
        _ContactLine(
          icon: Icons.local_laundry_service_outlined,
          text: '$orderCount pesanan',
        ),
      ],
    ),
  );
}

class _ContactLine extends StatelessWidget {
  const _ContactLine({required this.icon, required this.text});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 15, color: muted),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Color(0xFF586A7F), fontSize: 12),
        ),
      ),
    ],
  );
}

class _ServicesPage extends StatelessWidget {
  const _ServicesPage({
    required this.services,
    required this.onAdd,
    required this.onEdit,
    required this.onDelete,
  });
  final List<LaundryService> services;
  final VoidCallback onAdd;
  final ValueChanged<LaundryService> onEdit;
  final ValueChanged<LaundryService> onDelete;

  @override
  Widget build(BuildContext context) => _PageContent(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _PageHeading(
          title: 'Layanan laundry',
          subtitle: 'Atur jenis layanan, harga, dan estimasi pengerjaan.',
          trailing: ElevatedButton.icon(
            onPressed: onAdd,
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Tambah layanan'),
          ),
        ),
        const SizedBox(height: 20),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth > 1050
                ? 3
                : constraints.maxWidth > 650
                ? 2
                : 1;
            final gap = 14.0;
            final width =
                (constraints.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: services
                  .map(
                    (service) => SizedBox(
                      width: width,
                      child: _ServiceCard(
                        service: service,
                        onEdit: () => onEdit(service),
                        onDelete: () => onDelete(service),
                      ),
                    ),
                  )
                  .toList(),
            );
          },
        ),
      ],
    ),
  );
}

class _ServiceCard extends StatelessWidget {
  const _ServiceCard({
    required this.service,
    required this.onEdit,
    required this.onDelete,
  });
  final LaundryService service;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(17),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFFEAF0F6)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: paleBlue,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.local_laundry_service_outlined,
                color: blue,
              ),
            ),
            const Spacer(),
            IconButton(
              tooltip: 'Ubah layanan',
              onPressed: onEdit,
              icon: const Icon(Icons.edit_outlined, size: 18, color: muted),
            ),
            IconButton(
              tooltip: 'Hapus layanan',
              onPressed: onDelete,
              icon: const Icon(
                Icons.delete_outline,
                size: 18,
                color: Color(0xFFCB6565),
              ),
            ),
          ],
        ),
        const SizedBox(height: 13),
        Text(
          service.name,
          style: const TextStyle(
            color: navy,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          service.description,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: muted, fontSize: 12, height: 1.4),
        ),
        const SizedBox(height: 15),
        Row(
          children: [
            Expanded(
              child: Text(
                '${formatRupiah(service.price)} / ${service.unit}',
                style: const TextStyle(
                  color: blue,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ),
            Text(
              service.duration,
              style: const TextStyle(color: muted, fontSize: 11),
            ),
          ],
        ),
      ],
    ),
  );
}

class _CustomerServicesPage extends StatelessWidget {
  const _CustomerServicesPage({required this.services, required this.onOrder});

  final List<LaundryService> services;
  final ValueChanged<LaundryService> onOrder;

  @override
  Widget build(BuildContext context) => _PageContent(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _PageHeading(
          title: 'Pilih layanan laundry',
          subtitle:
              'Pesan tanpa menentukan berat. Petugas akan menimbang cucian '
              'dan menghitung biaya setelah diterima.',
        ),
        const SizedBox(height: 20),
        _Panel(
          title: 'Layanan tersedia',
          subtitle: 'Harga akan ditampilkan setelah petugas menimbang pakaian.',
          child: LayoutBuilder(
            builder: (context, constraints) {
              const availableNames = [
                'Cuci Kering',
                'Cuci Setrika',
                'Setrika Saja',
                'Express',
              ];
              final group = services
                  .where((service) => availableNames.contains(service.name))
                  .toList();
              if (group.isEmpty) {
                return const _EmptyState(
                  icon: Icons.local_laundry_service_outlined,
                  message: 'Layanan belum tersedia.',
                );
              }
              final columns = constraints.maxWidth > 950
                  ? 2
                  : constraints.maxWidth > 600
                  ? 2
                  : 1;
              final gap = 14.0;
              final width =
                  (constraints.maxWidth - gap * (columns - 1)) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: group
                    .map(
                      (service) => SizedBox(
                        width: width,
                        child: _CustomerServiceCard(
                          service: service,
                          onOrder: () => onOrder(service),
                        ),
                      ),
                    )
                    .toList(),
              );
            },
          ),
        ),
      ],
    ),
  );
}

class _CustomerServiceCard extends StatelessWidget {
  const _CustomerServiceCard({required this.service, required this.onOrder});

  final LaundryService service;
  final VoidCallback onOrder;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: const Color(0xFFFCFDFE),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0xFFEAF0F6)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: paleBlue,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(_serviceIcon(service.name), color: blue),
            ),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFFEAF3FF),
                borderRadius: BorderRadius.circular(999),
              ),
              child: const Text(
                'Tanpa biaya awal',
                style: TextStyle(
                  color: blue,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          service.name,
          style: const TextStyle(
            color: navy,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          service.description,
          style: const TextStyle(color: muted, fontSize: 12, height: 1.45),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  const Icon(Icons.schedule_rounded, size: 16, color: muted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Estimasi ${service.duration}',
                      style: const TextStyle(color: muted, fontSize: 11),
                    ),
                  ),
                ],
              ),
            ),
            ElevatedButton.icon(
              onPressed: onOrder,
              icon: const Icon(Icons.add_shopping_cart_outlined, size: 16),
              label: const Text('Pesan'),
            ),
          ],
        ),
      ],
    ),
  );
}

IconData _serviceIcon(String name) => switch (name) {
  'Cuci Kering' => Icons.dry_cleaning_outlined,
  'Cuci Setrika' => Icons.iron_outlined,
  'Setrika Saja' => Icons.iron_rounded,
  'Express' => Icons.bolt_rounded,
  _ => Icons.local_laundry_service_outlined,
};

class _ReportsPage extends StatefulWidget {
  const _ReportsPage({required this.data});
  final LaundryData data;

  @override
  State<_ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<_ReportsPage> {
  static const _periods = ['Harian', 'Mingguan', 'Bulanan'];
  String _selectedPeriod = 'Harian';
  DateTime _selectedDate = DateTime.now();

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final todayStart = _calendarDate(now);
    final weekStart = todayStart.subtract(
      Duration(days: todayStart.weekday - 1),
    );
    final monthStart = DateTime(now.year, now.month);
    final revenueEntries = widget.data.orders.expand(_revenueEntries).toList();
    final dailyIncome = _sumRevenue(
      revenueEntries,
      todayStart,
      todayStart.add(const Duration(days: 1)),
    );
    final weeklyIncome = _sumRevenue(
      revenueEntries,
      weekStart,
      weekStart.add(const Duration(days: 7)),
    );
    final monthlyIncome = _sumRevenue(
      revenueEntries,
      monthStart,
      DateTime(now.year, now.month + 1),
    );
    final acceptedOrders = widget.data.orders
        .where(
          (order) =>
              order.status != 'Menunggu Konfirmasi' &&
              order.status != 'Ditolak',
        )
        .toList();
    final services = <String, int>{};
    for (final order in acceptedOrders) {
      services.update(
        order.serviceName,
        (count) => count + 1,
        ifAbsent: () => 1,
      );
    }
    final topService = services.entries.isEmpty
        ? 'Belum ada data'
        : (services.entries.toList()
                ..sort((a, b) => b.value.compareTo(a.value)))
              .first
              .key;
    final unpaid = acceptedOrders.where((item) => !item.isPaid).toList();
    final chartData = _chartData(revenueEntries);
    final metrics = [
      ('Pendapatan harian', formatRupiah(dailyIncome), Icons.today),
      ('Pendapatan mingguan', formatRupiah(weeklyIncome), Icons.date_range),
      (
        'Pendapatan bulanan',
        formatRupiah(monthlyIncome),
        Icons.calendar_month_outlined,
      ),
      ('Total pesanan', '${widget.data.orders.length}', Icons.receipt_long),
      (
        'Jumlah pelanggan',
        '${widget.data.customers.length}',
        Icons.people_alt_outlined,
      ),
      ('Layanan terlaris', topService, Icons.local_laundry_service),
    ];

    return _PageContent(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _PageHeading(
            title: 'Laporan penjualan',
            subtitle: 'Ringkasan pendapatan, pesanan, dan pembayaran.',
          ),
          const SizedBox(height: 20),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth > 900
                  ? 3
                  : constraints.maxWidth > 570
                  ? 2
                  : 1;
              final gap = 13.0;
              final width =
                  (constraints.maxWidth - gap * (columns - 1)) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: metrics
                    .map(
                      (metric) => SizedBox(
                        width: width,
                        child: _ReportMetric(
                          title: metric.$1,
                          value: metric.$2,
                          icon: metric.$3,
                        ),
                      ),
                    )
                    .toList(),
              );
            },
          ),
          const SizedBox(height: 18),
          _Panel(
            title: 'Grafik pendapatan ${_selectedPeriod.toLowerCase()}',
            subtitle:
                '${chartData.rangeLabel} · Total ${formatRupiah(chartData.total)}',
            child: Column(
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final periodSelector = DropdownButtonFormField<String>(
                      initialValue: _selectedPeriod,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Periode',
                        isDense: true,
                      ),
                      items: _periods
                          .map(
                            (period) => DropdownMenuItem(
                              value: period,
                              child: Text(period),
                            ),
                          )
                          .toList(),
                      onChanged: (period) {
                        if (period != null) {
                          setState(() => _selectedPeriod = period);
                        }
                      },
                    );
                    final dateSelector = Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Tanggal sebelumnya',
                          onPressed: () => setState(
                            () =>
                                _selectedDate = _calendarDate(_selectedDate)
                                    .subtract(const Duration(days: 1)),
                          ),
                          icon: const Icon(Icons.chevron_left_rounded),
                        ),
                        OutlinedButton.icon(
                          onPressed: _selectDate,
                          icon: const Icon(
                            Icons.calendar_today_outlined,
                            size: 17,
                          ),
                          label: Text(formatDate(_selectedDate)),
                        ),
                        IconButton(
                          tooltip: 'Tanggal berikutnya',
                          onPressed: () => setState(
                            () =>
                                _selectedDate = _calendarDate(_selectedDate)
                                    .add(const Duration(days: 1)),
                          ),
                          icon: const Icon(Icons.chevron_right_rounded),
                        ),
                      ],
                    );
                    if (constraints.maxWidth < 480) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          periodSelector,
                          const SizedBox(height: 10),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: dateSelector,
                          ),
                        ],
                      );
                    }
                    return Row(
                      children: [
                        SizedBox(width: 200, child: periodSelector),
                        const SizedBox(width: 12),
                        dateSelector,
                      ],
                    );
                  },
                ),
                const SizedBox(height: 14),
                _ReportIncomeChart(
                  values: chartData.values,
                  labels: chartData.labels,
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          _Panel(
            title: 'Pesanan belum lunas',
            subtitle: '${unpaid.length} transaksi masih memiliki sisa tagihan',
            child: unpaid.isEmpty
                ? const _EmptyState(
                    icon: Icons.check_circle_outline,
                    message: 'Semua transaksi telah lunas.',
                  )
                : Column(
                    children: unpaid
                        .map(
                          (order) => Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _OrderSummaryRow(order: order),
                          ),
                        )
                        .toList(),
                  ),
          ),
          const SizedBox(height: 18),
          _Panel(
            title: 'Ekspor data',
            subtitle:
                'Salin laporan transaksi dalam format CSV untuk digunakan '
                'di spreadsheet.',
            child: ElevatedButton.icon(
              onPressed: () async {
                final csv = StringBuffer(
                  'No. Transaksi,Pelanggan,Layanan,Tanggal,Total,Dibayar,Sisa,Status\n',
                );
                for (final order in widget.data.orders) {
                  csv.writeln(
                    '${_csvField(order.id)},'
                    '${_csvField(order.customerName)},'
                    '${_csvField(order.serviceName)},'
                    '${formatDate(order.receivedAt)},'
                    '${order.total},${order.paid},${order.balance},'
                    '${_csvField(order.status)}',
                  );
                }
                await Clipboard.setData(ClipboardData(text: csv.toString()));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Laporan CSV disalin ke clipboard.'),
                    ),
                  );
                }
              },
              icon: const Icon(Icons.content_copy_outlined, size: 18),
              label: const Text('Salin laporan CSV'),
            ),
          ),
        ],
      ),
    );
  }

  _ReportChartData _chartData(List<_RevenueEntry> entries) {
    final date = _calendarDate(_selectedDate);
    if (_selectedPeriod == 'Harian') {
      final values = List<int>.generate(6, (index) {
        final start = date.add(Duration(hours: index * 4));
        return _sumRevenue(entries, start, start.add(const Duration(hours: 4)));
      });
      return _ReportChartData(
        values: values,
        labels: const ['00-04', '04-08', '08-12', '12-16', '16-20', '20-24'],
        rangeLabel: formatDate(date),
      );
    }
    if (_selectedPeriod == 'Mingguan') {
      final start = date.subtract(Duration(days: date.weekday - 1));
      const weekdayNames = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];
      final dates = List<DateTime>.generate(
        7,
        (index) => start.add(Duration(days: index)),
      );
      return _ReportChartData(
        values: dates
            .map(
              (day) =>
                  _sumRevenue(entries, day, day.add(const Duration(days: 1))),
            )
            .toList(),
        labels: dates
            .map((day) => '${weekdayNames[day.weekday - 1]} ${day.day}')
            .toList(),
        rangeLabel:
            '${formatDate(start)} - ${formatDate(start.add(const Duration(days: 6)))}',
      );
    }

    final monthStart = DateTime(date.year, date.month);
    final daysInMonth = DateTime(date.year, date.month + 1, 0).day;
    final dates = List<DateTime>.generate(
      daysInMonth,
      (index) => monthStart.add(Duration(days: index)),
    );
    return _ReportChartData(
      values: dates
          .map(
            (day) =>
                _sumRevenue(entries, day, day.add(const Duration(days: 1))),
          )
          .toList(),
      labels: dates.map((day) => day.day.toString().padLeft(2, '0')).toList(),
      rangeLabel:
          '${formatDate(monthStart)} - ${formatDate(DateTime(date.year, date.month + 1, 0))}',
    );
  }

  Future<void> _selectDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (selected != null) {
      setState(() => _selectedDate = selected);
    }
  }
}

class _ReportChartData {
  const _ReportChartData({
    required this.values,
    required this.labels,
    required this.rangeLabel,
  });

  final List<int> values;
  final List<String> labels;
  final String rangeLabel;

  int get total => values.fold(0, (sum, value) => sum + value);
}

String _csvField(String value) => '"${value.replaceAll('"', '""')}"';

class _ReportIncomeChart extends StatelessWidget {
  const _ReportIncomeChart({required this.values, required this.labels});

  final List<int> values;
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    final maxValue = values.fold<int>(
      0,
      (max, value) => value > max ? value : max,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final itemWidth = values.length > 14 ? 42.0 : 62.0;
        final contentWidth = itemWidth * values.length;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: contentWidth < constraints.maxWidth
                ? constraints.maxWidth
                : contentWidth,
            height: 190,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: List.generate(values.length, (index) {
                final value = values[index];
                final height = maxValue == 0 ? 4.0 : 105.0 * value / maxValue;
                return SizedBox(
                  width: itemWidth,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      SizedBox(
                        height: 18,
                        child: Text(
                          value == 0 ? '—' : compactRupiah(value),
                          maxLines: 1,
                          overflow: TextOverflow.clip,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: muted, fontSize: 9),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        width: 20,
                        height: height,
                        decoration: BoxDecoration(
                          color: blue,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(6),
                          ),
                        ),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        labels[index],
                        maxLines: 1,
                        style: const TextStyle(color: muted, fontSize: 9),
                      ),
                    ],
                  ),
                );
              }),
            ),
          ),
        );
      },
    );
  }
}

class _ReportMetric extends StatelessWidget {
  const _ReportMetric({
    required this.title,
    required this.value,
    required this.icon,
  });
  final String title;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(17),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(13),
      border: Border.all(color: const Color(0xFFEAF0F6)),
    ),
    child: Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: paleBlue,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: blue, size: 19),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(color: muted, fontSize: 11)),
              const SizedBox(height: 5),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: navy,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _PaymentVerificationPage extends StatelessWidget {
  const _PaymentVerificationPage({
    required this.orders,
    required this.onMarkCashPaid,
    required this.onApprovePayment,
    required this.onRejectPayment,
  });

  final List<LaundryOrder> orders;
  final ValueChanged<LaundryOrder> onMarkCashPaid;
  final void Function(LaundryOrder, LaundryPayment) onApprovePayment;
  final void Function(LaundryOrder, LaundryPayment) onRejectPayment;

  @override
  Widget build(BuildContext context) {
    final cashOrders = orders
        .where(
          (order) =>
              order.paymentMethod == 'Tunai' &&
              !order.isPaid &&
              order.status != 'Ditolak',
        )
        .toList();
    final pendingProofs = orders
        .expand(
          (order) => order.payments
              .where((payment) => payment.status == 'Menunggu Verifikasi')
              .map((payment) => (order, payment)),
        )
        .toList();
    return _PageContent(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _PageHeading(
            title: 'Pembayaran tunai',
            subtitle:
                'QRIS diverifikasi otomatis oleh Midtrans. Konfirmasikan '
                'tunai hanya setelah uang diterima.',
          ),
          const SizedBox(height: 20),
          _Panel(
            title: 'Pembayaran tunai di tempat',
            subtitle:
                'Tidak ada nominal yang perlu diinput. Pastikan pelanggan '
                'telah membayar total sisa tagihan.',
            child: cashOrders.isEmpty
                ? const _EmptyState(
                    icon: Icons.payments_outlined,
                    message: 'Tidak ada pembayaran tunai yang menunggu.',
                  )
                : Column(
                    children: cashOrders
                        .map(
                          (order) => Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(
                              children: [
                                Expanded(child: _OrderSummaryRow(order: order)),
                                const SizedBox(width: 8),
                                OutlinedButton(
                                  onPressed: () => onMarkCashPaid(order),
                                  child: const Text('Tunai diterima'),
                                ),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                  ),
          ),
          if (pendingProofs.isNotEmpty) ...[
            const SizedBox(height: 18),
            _Panel(
              title: 'Bukti pembayaran QRIS',
              subtitle: '${pendingProofs.length} bukti menunggu verifikasi.',
              child: Column(
                children: pendingProofs
                    .map(
                      (entry) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _PendingPaymentCard(
                          order: entry.$1,
                          payment: entry.$2,
                          onApprove: () => onApprovePayment(entry.$1, entry.$2),
                          onReject: () => onRejectPayment(entry.$1, entry.$2),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PendingPaymentCard extends StatelessWidget {
  const _PendingPaymentCard({
    required this.order,
    required this.payment,
    required this.onApprove,
    required this.onReject,
  });

  final LaundryOrder order;
  final LaundryPayment payment;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFFFCFDFE),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0xFFEAF0F6)),
    ),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final proof = payment.proofBase64 != null
            ? ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 230),
                child: Image.memory(
                  base64Decode(payment.proofBase64!),
                  fit: BoxFit.contain,
                ),
              )
            : payment.proofDownloadUrl != null
            ? ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 230),
                child: Image.network(
                  payment.proofDownloadUrl!,
                  fit: BoxFit.contain,
                  errorBuilder: (context, error, stackTrace) => const Text(
                    'Bukti pembayaran gagal dimuat dari Firebase Storage.',
                    style: TextStyle(color: Colors.redAccent, fontSize: 11),
                  ),
                ),
              )
            : const _EmptyState(
                icon: Icons.image_not_supported_outlined,
                message: 'Bukti pembayaran tidak ditemukan.',
              );
        final details = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              order.customerName,
              style: const TextStyle(
                color: navy,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${order.id} · ${order.serviceName}',
              style: const TextStyle(color: muted, fontSize: 11),
            ),
            const SizedBox(height: 8),
            _SummaryLine(
              label: 'Metode',
              value: payment.method,
              icon: Icons.payments_outlined,
            ),
            const SizedBox(height: 7),
            _SummaryLine(
              label: 'Nominal',
              value: formatRupiah(payment.amount),
              icon: Icons.price_check_outlined,
            ),
            if (payment.proofName != null) ...[
              const SizedBox(height: 7),
              Text(
                'File: ${payment.proofName}',
                style: const TextStyle(color: muted, fontSize: 11),
              ),
            ],
            const SizedBox(height: 12),
            proof,
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: onReject,
                  child: const Text('Tolak bukti'),
                ),
                ElevatedButton.icon(
                  onPressed:
                      payment.proofBase64 == null &&
                          payment.proofDownloadUrl == null
                      ? null
                      : onApprove,
                  icon: const Icon(Icons.check, size: 17),
                  label: const Text('Setujui & lunaskan'),
                ),
              ],
            ),
          ],
        );
        return details;
      },
    ),
  );
}

class _RejectionReasonDialog extends StatefulWidget {
  @override
  State<_RejectionReasonDialog> createState() => _RejectionReasonDialogState();
}

class _RejectionReasonDialogState extends State<_RejectionReasonDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Tolak bukti pembayaran'),
    content: TextField(
      controller: _reason,
      autofocus: true,
      maxLines: 3,
      decoration: const InputDecoration(
        labelText: 'Alasan penolakan',
        hintText: 'Contoh: nominal atau bukti tidak sesuai',
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Batal'),
      ),
      ElevatedButton(
        onPressed: () {
          if (_reason.text.trim().isEmpty) return;
          Navigator.pop(context, _reason.text.trim());
        },
        child: const Text('Tolak bukti'),
      ),
    ],
  );
}

class _PaymentSettingsPage extends StatefulWidget {
  const _PaymentSettingsPage({
    required this.firebaseServices,
    required this.storage,
  });

  final FirebaseServices? firebaseServices;
  final LaundryStorage storage;

  @override
  State<_PaymentSettingsPage> createState() => _PaymentSettingsPageState();
}

class _PaymentSettingsPageState extends State<_PaymentSettingsPage> {
  QrisImage? _savedImage;
  LocalQrisImage? _savedLocalImage;
  Uint8List? _previewBytes;
  String? _previewName;
  String? _previewExtension;
  String? _loadError;
  bool _loading = true;
  bool _saving = false;
  bool _deleting = false;

  bool get _hasSavedImage => _savedImage != null || _savedLocalImage != null;

  @override
  void initState() {
    super.initState();
    _loadQris();
  }

  Future<void> _loadQris() async {
    final services = widget.firebaseServices;
    if (services == null) {
      try {
        final image = await widget.storage.loadLocalQris();
        if (!mounted) return;
        setState(() {
          _savedLocalImage = image;
          _loading = false;
        });
      } on FormatException catch (error) {
        if (!mounted) return;
        setState(() {
          _loadError = 'Data QRIS lokal tidak valid: ${error.message}';
          _loading = false;
        });
      } on PlatformException catch (error) {
        if (!mounted) return;
        setState(() {
          _loadError = 'Gagal membaca QRIS di perangkat: ${error.message}';
          _loading = false;
        });
      }
      return;
    }
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final image = await services.getQrisImage();
      if (!mounted) return;
      setState(() {
        _savedImage = image;
        _loading = false;
      });
    } on FirebaseException catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError =
            'Gagal memuat QRIS dari Firestore: ${error.message ?? error.code}';
        _loading = false;
      });
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = 'Gagal membaca QRIS dari Firebase: ${error.message}';
        _loading = false;
      });
    } on FormatException catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = 'Metadata QRIS tidak valid: ${error.message}';
        _loading = false;
      });
    }
  }

  Future<void> _pickQris() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png'],
    );
    if (files.isEmpty) return;
    final file = files.single;
    final extension = file.extension?.toLowerCase();
    if (extension == null || !{'jpg', 'jpeg', 'png'}.contains(extension)) {
      _showMessage('Pilih file QRIS berformat JPG, JPEG, atau PNG.');
      return;
    }
    final size = await file.length();
    if (size == null) {
      _showMessage('File QRIS tidak dapat dibaca.');
      return;
    }
    final maxSize = widget.firebaseServices == null
        ? 1024 * 1024
        : 5 * 1024 * 1024;
    if (size == 0 || size > maxSize) {
      _showMessage(
        widget.firebaseServices == null
            ? 'Ukuran QRIS maksimal 1 MB untuk penyimpanan perangkat.'
            : 'Ukuran gambar QRIS harus lebih kecil dari 5 MB.',
      );
      return;
    }
    final bytes = await file.readAsBytes();
    if (!_hasSupportedSignature(bytes, extension)) {
      _showMessage('Isi file tidak sesuai dengan format gambar yang dipilih.');
      return;
    }
    if (!mounted) return;
    setState(() {
      _previewBytes = bytes;
      _previewName = file.name;
      _previewExtension = extension;
    });
  }

  bool _hasSupportedSignature(Uint8List bytes, String extension) {
    if (extension == 'png') {
      const signature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
      if (bytes.length < signature.length) return false;
      for (var index = 0; index < signature.length; index++) {
        if (bytes[index] != signature[index]) return false;
      }
      return true;
    }
    return (extension == 'jpg' || extension == 'jpeg') &&
        bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF;
  }

  Future<void> _saveQris() async {
    final services = widget.firebaseServices;
    final bytes = _previewBytes;
    final fileName = _previewName;
    final extension = _previewExtension;
    if (bytes == null || fileName == null || extension == null) {
      _showMessage('Unggah gambar QRIS untuk melihat preview terlebih dahulu.');
      return;
    }
    setState(() => _saving = true);
    try {
      if (services == null) {
        final contentType = extension == 'png' ? 'image/png' : 'image/jpeg';
        await widget.storage.saveLocalQris(
          bytes: bytes,
          fileName: fileName,
          contentType: contentType,
        );
        if (!mounted) return;
        setState(() {
          _savedImage = null;
          _savedLocalImage = LocalQrisImage(
            bytes: bytes,
            fileName: fileName,
            contentType: contentType,
          );
          _previewBytes = null;
          _previewName = null;
          _previewExtension = null;
          _saving = false;
        });
        _showMessage(
          'QRIS tersimpan di perangkat ini dan dapat digunakan pelanggan lokal.',
        );
        return;
      }
      final image = await services.saveQrisImage(
        bytes: bytes,
        fileName: fileName,
        extension: extension,
      );
      if (!mounted) return;
      setState(() {
        _savedImage = image;
        _savedLocalImage = null;
        _previewBytes = null;
        _previewName = null;
        _previewExtension = null;
        _saving = false;
      });
      _showMessage('QRIS resmi berhasil disimpan.');
    } on FirebaseException catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showMessage('Gagal menyimpan QRIS: ${error.message ?? error.code}');
    } on StateError catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showMessage(error.message);
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showMessage('Gagal menyimpan QRIS di perangkat: ${error.message}');
    }
  }

  Future<void> _deleteQris() async {
    final services = widget.firebaseServices;
    final confirmed =
        await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Hapus QRIS?'),
            content: const Text(
              'Pelanggan tidak dapat memilih pembayaran QRIS setelah gambar '
              'dihapus.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Batal'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Colors.red),
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Hapus QRIS'),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) return;
    setState(() => _deleting = true);
    try {
      if (services == null) await widget.storage.deleteLocalQris();
      final imageRemoved = services == null
          ? true
          : await services.deleteQrisImage();
      if (!mounted) return;
      setState(() {
        _savedImage = null;
        _savedLocalImage = null;
        _previewBytes = null;
        _previewName = null;
        _previewExtension = null;
        _deleting = false;
      });
      _showMessage(
        imageRemoved ? 'QRIS berhasil dihapus.' : 'QRIS dinonaktifkan, tetapi file lama gagal dihapus dari Storage.',
      );
    } on FirebaseException catch (error) {
      if (!mounted) return;
      setState(() => _deleting = false);
      _showMessage('Gagal menghapus QRIS: ${error.message ?? error.code}');
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() => _deleting = false);
      _showMessage('Gagal menghapus QRIS: ${error.message}');
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => _PageContent(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _PageHeading(
          title: 'Pengaturan Pembayaran',
          subtitle: 'Kelola QRIS resmi yang ditampilkan kepada pelanggan.',
        ),
        const SizedBox(height: 20),
        _Panel(
          title: 'QRIS Bersih Laundry',
          subtitle: widget.firebaseServices == null
              ? 'Mode lokal menyimpan QRIS hanya di perangkat ini.'
              : 'QRIS disimpan di Firebase Storage dan Firestore.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_loadError != null)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF7E5),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline, color: Color(0xFF956A1D)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _loadError!,
                          style: const TextStyle(
                            color: Color(0xFF795B20),
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (_loading)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator(),
                  ),
                )
              else if (_previewBytes != null)
                _QrisPreview(
                  image: Image.memory(_previewBytes!, fit: BoxFit.contain),
                  label: 'Preview · ${_previewName ?? 'QRIS'}',
                )
              else if (_savedImage != null)
                _QrisPreview(
                  image: Image.network(
                    _savedImage!.downloadUrl,
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) => const Text(
                      'Gambar QRIS gagal dimuat dari Firebase Storage.',
                      style: TextStyle(color: Colors.redAccent),
                    ),
                  ),
                  label: 'QRIS aktif · ${_savedImage!.fileName}',
                )
              else if (_savedLocalImage != null)
                _QrisPreview(
                  image: Image.memory(
                    _savedLocalImage!.bytes,
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) => const Text(
                      'Gambar QRIS lokal tidak dapat dibuka.',
                      style: TextStyle(color: Colors.redAccent),
                    ),
                  ),
                  label:
                      'QRIS aktif di perangkat ini · '
                      '${_savedLocalImage!.fileName}',
                )
              else if (_loadError == null)
                const _EmptyState(
                  icon: Icons.qr_code_2_rounded,
                  message:
                      'Belum ada QRIS tersimpan. Unggah QRIS resmi dari '
                      'penyedia pembayaran laundry.',
                ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  OutlinedButton.icon(
                    onPressed: _loading || _saving || _deleting
                        ? null
                        : _pickQris,
                    icon: const Icon(Icons.upload_file_outlined, size: 17),
                    label: Text(_hasSavedImage ? 'Ganti QRIS' : 'Upload QRIS'),
                  ),
                  ElevatedButton.icon(
                    onPressed: _previewBytes == null || _saving || _deleting
                        ? null
                        : _saveQris,
                    icon: _saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.save_outlined, size: 17),
                    label: const Text('Simpan QRIS'),
                  ),
                  if (_hasSavedImage)
                    TextButton.icon(
                      onPressed: _deleting || _saving ? null : _deleteQris,
                      icon: const Icon(Icons.delete_outline, size: 17),
                      label: const Text('Hapus QRIS'),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.redAccent,
                      ),
                    ),
                  if (_previewBytes != null)
                    TextButton(
                      onPressed: _saving
                          ? null
                          : () => setState(() {
                              _previewBytes = null;
                              _previewName = null;
                              _previewExtension = null;
                            }),
                      child: const Text('Batalkan preview'),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Format JPG, JPEG, atau PNG · Maksimal '
                '${widget.firebaseServices == null ? '1 MB' : '5 MB'}. '
                'QRIS tidak dibuat oleh aplikasi; unggah kode resmi milik '
                'laundry.',
                style: TextStyle(color: muted, fontSize: 12),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _QrisImageDisplay extends StatelessWidget {
  const _QrisImageDisplay({this.imageUrl, this.imageBytes});

  final String? imageUrl;
  final Uint8List? imageBytes;

  @override
  Widget build(BuildContext context) {
    final bytes = imageBytes;
    if (bytes != null) {
      return Image.memory(
        bytes,
        fit: BoxFit.contain,
        errorBuilder: (context, error, stackTrace) =>
            const Text('Gambar QRIS gagal dimuat.'),
      );
    }
    final url = imageUrl;
    if (url == null) return const SizedBox.shrink();
    return Image.network(
      url,
      fit: BoxFit.contain,
      errorBuilder: (context, error, stackTrace) =>
          const Text('Gambar QRIS gagal dimuat.'),
    );
  }
}

class _QrisPreview extends StatelessWidget {
  const _QrisPreview({required this.image, required this.label});

  final Widget image;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFFF7F9FC),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0xFFE6EBF2)),
    ),
    child: Column(
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360, maxHeight: 320),
          child: image,
        ),
        const SizedBox(height: 8),
        Text(label, style: const TextStyle(color: muted, fontSize: 12)),
      ],
    ),
  );
}

class _SettingsPage extends StatefulWidget {
  const _SettingsPage({
    required this.data,
    required this.onSave,
    required this.onLogout,
    required this.firebaseAuthEnabled,
  });
  final LaundryData data;
  final Future<bool> Function() onSave;
  final VoidCallback onLogout;
  final bool firebaseAuthEnabled;

  @override
  State<_SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<_SettingsPage> {
  late final _name = TextEditingController(text: widget.data.businessName);
  late final _address = TextEditingController(
    text: widget.data.businessAddress,
  );
  late final _phone = TextEditingController(text: widget.data.businessPhone);

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty || _phone.text.trim().isEmpty) {
      _showMessage('Nama usaha dan telepon wajib diisi.');
      return;
    }
    widget.data
      ..businessName = _name.text.trim()
      ..businessAddress = _address.text.trim()
      ..businessPhone = _phone.text.trim();
    final saved = await widget.onSave();
    if (mounted && saved) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pengaturan usaha berhasil disimpan.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => _PageContent(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _PageHeading(
          title: 'Pengaturan aplikasi',
          subtitle: 'Kelola profil usaha dan akses akun aplikasi.',
        ),
        const SizedBox(height: 20),
        _Panel(
          title: 'Profil usaha',
          subtitle: 'Informasi ini tampil pada navigasi dan nota transaksi.',
          child: Column(
            children: [
              TextField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Nama usaha'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _address,
                decoration: const InputDecoration(labelText: 'Alamat usaha'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Nomor telepon usaha',
                ),
              ),
              const SizedBox(height: 15),
              Align(
                alignment: Alignment.centerRight,
                child: ElevatedButton.icon(
                  onPressed: _save,
                  icon: const Icon(Icons.save_outlined, size: 17),
                  label: const Text('Simpan pengaturan'),
                ),
              ),
            ],
          ),
        ),
        if (!widget.firebaseAuthEnabled) ...[
          const SizedBox(height: 18),
          _Panel(
            title: 'Akun demo',
            subtitle: 'Akun contoh untuk menguji tampilan tiap peran.',
            child: const Column(
              children: [
                _AccountRow(
                  icon: Icons.admin_panel_settings_outlined,
                  title: 'Administrator',
                  detail: 'admin · admin123',
                ),
                Divider(height: 24),
                _AccountRow(
                  icon: Icons.person_outline_rounded,
                  title: 'Pelanggan (Nadia Putri)',
                  detail: 'pelanggan · pelanggan123',
                ),
                SizedBox(height: 14),
                Text(
                  'Akun contoh ini hanya untuk demo lokal. Gunakan autentikasi '
                  'server dan kata sandi terenkripsi sebelum dipakai secara '
                  'produksi.',
                  style: TextStyle(color: muted, fontSize: 11, height: 1.5),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 18),
        OutlinedButton.icon(
          onPressed: widget.onLogout,
          icon: const Icon(Icons.logout_rounded),
          label: const Text('Keluar dari aplikasi'),
        ),
      ],
    ),
  );
}

class _AccountRow extends StatelessWidget {
  const _AccountRow({
    required this.icon,
    required this.title,
    required this.detail,
  });
  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, color: blue, size: 20),
      const SizedBox(width: 12),
      Expanded(
        child: Text(
          title,
          style: const TextStyle(color: navy, fontWeight: FontWeight.w600),
        ),
      ),
      Expanded(
        flex: 2,
        child: Text(
          detail,
          textAlign: TextAlign.right,
          style: const TextStyle(color: muted, fontSize: 12),
        ),
      ),
    ],
  );
}

class _CustomerDialog extends StatefulWidget {
  const _CustomerDialog({this.customer});
  final LaundryCustomer? customer;
  @override
  State<_CustomerDialog> createState() => _CustomerDialogState();
}

class _CustomerDialogState extends State<_CustomerDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.customer?.name ?? '');
  late final _phone = TextEditingController(text: widget.customer?.phone ?? '');
  late final _address = TextEditingController(
    text: widget.customer?.address ?? '',
  );

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.customer == null ? 'Tambah pelanggan' : 'Ubah pelanggan',
    ),
    content: SizedBox(
      width: 430,
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Nama pelanggan'),
              validator: _required,
            ),
            const SizedBox(height: 11),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Nomor telepon'),
              validator: _required,
            ),
            const SizedBox(height: 11),
            TextFormField(
              controller: _address,
              decoration: const InputDecoration(labelText: 'Alamat'),
              maxLines: 2,
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Batal'),
      ),
      ElevatedButton(
        onPressed: () {
          if (!_form.currentState!.validate()) return;
          final current = widget.customer;
          Navigator.pop(
            context,
            LaundryCustomer(
              id: current?.id ?? 'PLG-${DateTime.now().millisecondsSinceEpoch}',
              name: _name.text.trim(),
              phone: _phone.text.trim(),
              address: _address.text.trim(),
            ),
          );
        },
        child: const Text('Simpan'),
      ),
    ],
  );
}

class _ServiceDialog extends StatefulWidget {
  const _ServiceDialog({this.service});
  final LaundryService? service;
  @override
  State<_ServiceDialog> createState() => _ServiceDialogState();
}

class _ServiceDialogState extends State<_ServiceDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.service?.name ?? '');
  late final _price = TextEditingController(
    text: widget.service?.price.toString() ?? '',
  );
  late final _duration = TextEditingController(
    text: widget.service?.duration ?? '',
  );
  late final _description = TextEditingController(
    text: widget.service?.description ?? '',
  );
  late String _unit = widget.service?.unit ?? 'kg';

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _duration.dispose();
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.service == null ? 'Tambah layanan' : 'Ubah layanan'),
    content: SizedBox(
      width: 450,
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Nama layanan'),
                validator: _required,
              ),
              const SizedBox(height: 11),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _price,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'Harga (Rp)',
                      ),
                      validator: _required,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _unit,
                      decoration: const InputDecoration(labelText: 'Satuan'),
                      items: const [
                        DropdownMenuItem(value: 'kg', child: Text('Per kg')),
                        DropdownMenuItem(
                          value: 'item',
                          child: Text('Per item'),
                        ),
                      ],
                      onChanged: (value) =>
                          setState(() => _unit = value ?? 'kg'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 11),
              TextFormField(
                controller: _duration,
                decoration: const InputDecoration(
                  labelText: 'Estimasi pengerjaan',
                  hintText: 'Contoh: 2 hari',
                ),
                validator: _required,
              ),
              const SizedBox(height: 11),
              TextFormField(
                controller: _description,
                decoration: const InputDecoration(labelText: 'Deskripsi'),
                maxLines: 2,
              ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Batal'),
      ),
      ElevatedButton(
        onPressed: () {
          if (!_form.currentState!.validate()) return;
          final current = widget.service;
          Navigator.pop(
            context,
            LaundryService(
              id: current?.id ?? 'SRV-${DateTime.now().millisecondsSinceEpoch}',
              name: _name.text.trim(),
              unit: _unit,
              price: int.parse(_price.text),
              duration: _duration.text.trim(),
              description: _description.text.trim(),
            ),
          );
        },
        child: const Text('Simpan'),
      ),
    ],
  );
}

class _CustomerOrderDialog extends StatefulWidget {
  const _CustomerOrderDialog({
    required this.customer,
    required this.services,
    required this.initialService,
    required this.existingIds,
  });

  final LaundryCustomer customer;
  final List<LaundryService> services;
  final LaundryService initialService;
  final Set<String> existingIds;

  @override
  State<_CustomerOrderDialog> createState() => _CustomerOrderDialogState();
}

class _CustomerOrderDialogState extends State<_CustomerOrderDialog> {
  final _form = GlobalKey<FormState>();
  final _formScrollController = ScrollController();
  final _customerDataKey = GlobalKey();
  late final _name = TextEditingController(text: widget.customer.name);
  late final _phone = TextEditingController(text: widget.customer.phone);
  late final _address = TextEditingController(text: widget.customer.address);
  final _pickupNotes = TextEditingController();
  final _notes = TextEditingController();
  late LaundryService _service = widget.initialService;
  String? _handoverMethod;
  String? _receiptMethod;
  bool _showMethodValidation = false;

  @override
  void dispose() {
    _formScrollController.dispose();
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    _pickupNotes.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _selectHandoverMethod(String value) {
    setState(() => _handoverMethod = value);
    if (value == 'Jemput ke Rumah') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final context = _customerDataKey.currentContext;
        if (context != null) {
          Scrollable.ensureVisible(
            context,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  void _selectReceiptMethod(String value) {
    setState(() => _receiptMethod = value);
    if (value == 'Antar ke Rumah') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final context = _customerDataKey.currentContext;
        if (context != null) {
          Scrollable.ensureVisible(
            context,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  String _newId() {
    final now = DateTime.now();
    final date =
        '${now.year}${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}';
    final base = 'LS-$date-${now.millisecondsSinceEpoch % 1000000}';
    var id = base;
    var suffix = 1;
    while (widget.existingIds.contains(id)) {
      id = '$base-$suffix';
      suffix++;
    }
    return id;
  }

  Future<void> _showCheckoutReview() async {
    if (!_form.currentState!.validate()) return;
    if (_handoverMethod == null || _receiptMethod == null) {
      setState(() => _showMethodValidation = true);
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Periksa pesanan Anda'),
        content: SizedBox(
          width: 430,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _SummaryLine(
                  label: 'Pelanggan',
                  value: _name.text.trim(),
                  icon: Icons.person_outline,
                ),
                const SizedBox(height: 10),
                _SummaryLine(
                  label: 'WhatsApp',
                  value: _phone.text.trim(),
                  icon: Icons.phone_outlined,
                ),
                const SizedBox(height: 10),
                if (_handoverMethod == 'Jemput ke Rumah') ...[
                  _SummaryLine(
                    label: 'Alamat penjemputan',
                    value: _address.text.trim(),
                    icon: Icons.location_on_outlined,
                  ),
                  const SizedBox(height: 10),
                ],
                _SummaryLine(
                  label: 'Metode penyerahan',
                  value: _handoverMethod!,
                  icon: Icons.delivery_dining_outlined,
                ),
                const SizedBox(height: 10),
                _SummaryLine(
                  label: 'Metode penerimaan',
                  value: _receiptMethod!,
                  icon: Icons.inventory_2_outlined,
                ),
                const SizedBox(height: 10),
                if (_receiptMethod == 'Antar ke Rumah') ...[
                  _SummaryLine(
                    label: 'Penerima pengantaran',
                    value: '${_name.text.trim()} · ${_phone.text.trim()}',
                    icon: Icons.person_outline,
                  ),
                  const SizedBox(height: 10),
                  _SummaryLine(
                    label: 'Alamat pengantaran',
                    value: _address.text.trim(),
                    icon: Icons.location_on_outlined,
                  ),
                  const SizedBox(height: 10),
                ],
                if (_handoverMethod == 'Jemput ke Rumah' &&
                    _pickupNotes.text.trim().isNotEmpty) ...[
                  _SummaryLine(
                    label: 'Catatan lokasi',
                    value: _pickupNotes.text.trim(),
                    icon: Icons.notes_outlined,
                  ),
                  const SizedBox(height: 10),
                ],
                _SummaryLine(
                  label: 'Layanan',
                  value: _service.name,
                  icon: Icons.local_laundry_service_outlined,
                ),
                const SizedBox(height: 10),
                if (_notes.text.trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _SummaryLine(
                    label: 'Catatan',
                    value: _notes.text.trim(),
                    icon: Icons.notes_outlined,
                  ),
                ],
                const Divider(height: 24),
                _SummaryLine(
                  label: 'Biaya laundry',
                  value: 'Dihitung setelah penimbangan',
                  icon: Icons.receipt_long_outlined,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Periksa kembali'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Konfirmasi pesanan'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final receivedAt = DateTime.now();
    Navigator.pop(
      context,
      LaundryOrder(
        id: _newId(),
        customerId: widget.customer.id,
        customerName: _name.text.trim(),
        phone: _phone.text.trim(),
        address: _handoverMethod == 'Jemput ke Rumah'
            ? _address.text.trim()
            : _address.text.trim(),
        handoverMethod: _handoverMethod!,
        pickupAddress: _handoverMethod == 'Jemput ke Rumah'
            ? _address.text.trim()
            : '',
        pickupNotes: _handoverMethod == 'Jemput ke Rumah'
            ? _pickupNotes.text.trim()
            : '',
        pickupRecipientName: _handoverMethod == 'Jemput ke Rumah'
            ? _name.text.trim()
            : '',
        receiptMethod: _receiptMethod!,
        deliveryAddress: _receiptMethod == 'Antar ke Rumah'
            ? _address.text.trim()
            : '',
        deliveryRecipientName: _receiptMethod == 'Antar ke Rumah'
            ? _name.text.trim()
            : '',
        deliveryPhone: _receiptMethod == 'Antar ke Rumah'
            ? _phone.text.trim()
            : '',
        deliveryFee: 0,
        serviceName: _service.name,
        quantity: 0,
        unit: _service.unit,
        price: _service.price,
        total: 0,
        paid: 0,
        paymentMethod: '',
        status: 'Menunggu Konfirmasi',
        receivedAt: receivedAt,
        notes: _notes.text.trim(),
        payments: const [],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    title: const Text('Pemesanan laundry online'),
    content: SizedBox(
      width: 520,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            controller: _formScrollController,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const _SectionTitle(
                  title: 'Layanan pilihan',
                  subtitle: 'Berat dan biaya ditentukan petugas setelah cucian diterima.',
                ),
                Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: paleBlue,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(_serviceIcon(_service.name), color: blue),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _service.name,
                          style: const TextStyle(
                            color: navy,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text(
                        'Estimasi ${_service.duration}',
                        style: const TextStyle(color: muted, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  key: _customerDataKey,
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFCFDFE),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE6EBF2)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const _SectionTitle(
                        title: 'Data Pelanggan',
                        subtitle: 'Isi sekali. Data digunakan untuk penjemputan dan pengantaran.',
                      ),
                      TextFormField(
                        controller: _name,
                        decoration: const InputDecoration(
                          labelText: 'Nama lengkap pelanggan',
                          prefixIcon: Icon(Icons.person_outline),
                        ),
                        validator: _required,
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: _phone,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                          labelText: 'Nomor telepon/WhatsApp',
                          prefixIcon: Icon(Icons.phone_outlined),
                        ),
                        validator: _required,
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: _address,
                        decoration: const InputDecoration(
                          labelText: 'Alamat lengkap pelanggan',
                          prefixIcon: Icon(Icons.location_on_outlined),
                        ),
                        maxLines: 2,
                        validator: _required,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                const _SectionTitle(
                  title: 'Cara menyerahkan cucian',
                  subtitle: 'Pilih satu metode penyerahan.',
                ),
                RadioGroup<String>(
                  groupValue: _handoverMethod,
                  onChanged: (value) {
                    if (value != null) {
                      _selectHandoverMethod(value);
                    }
                  },
                  child: Column(
                    children: [
                      _MethodOptionCard(
                        title: 'Antar Sendiri ke Laundry',
                        subtitle: 'Bawa cucian langsung ke tempat laundry.',
                        icon: Icons.storefront_outlined,
                        selected: _handoverMethod == 'Antar Sendiri ke Laundry',
                        onTap: () =>
                            _selectHandoverMethod('Antar Sendiri ke Laundry'),
                      ),
                      const SizedBox(height: 8),
                      _MethodOptionCard(
                        title: 'Jemput ke Rumah',
                        subtitle: 'Petugas mengambil cucian ke alamat Anda.',
                        icon: Icons.delivery_dining_outlined,
                        selected: _handoverMethod == 'Jemput ke Rumah',
                        onTap: () => _selectHandoverMethod('Jemput ke Rumah'),
                      ),
                    ],
                  ),
                ),
                if (_showMethodValidation && _handoverMethod == null)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Pilih satu cara menyerahkan cucian.',
                        style: TextStyle(color: Colors.redAccent, fontSize: 11),
                      ),
                    ),
                  ),
                if (_handoverMethod == 'Jemput ke Rumah') ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F7FF),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.info_outline_rounded, color: blue, size: 18),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Penjemputan menggunakan data pelanggan di atas.',
                            style: TextStyle(color: muted, fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _pickupNotes,
                    decoration: const InputDecoration(
                      labelText: 'Catatan lokasi penjemputan (opsional)',
                      hintText: 'Contoh: patokan lokasi atau nomor rumah',
                      prefixIcon: Icon(Icons.notes_outlined),
                    ),
                    maxLines: 2,
                  ),
                ],
                const SizedBox(height: 18),
                const _SectionTitle(
                  title: 'Cara menerima cucian selesai',
                  subtitle: 'Pilihan ini terpisah dari metode penyerahan.',
                ),
                RadioGroup<String>(
                  groupValue: _receiptMethod,
                  onChanged: (value) {
                    if (value != null) {
                      _selectReceiptMethod(value);
                    }
                  },
                  child: Column(
                    children: [
                      _MethodOptionCard(
                        title: 'Ambil Sendiri di Laundry',
                        subtitle: 'Ambil cucian langsung setelah selesai.',
                        icon: Icons.storefront_outlined,
                        selected: _receiptMethod == 'Ambil Sendiri di Laundry',
                        onTap: () =>
                            _selectReceiptMethod('Ambil Sendiri di Laundry'),
                      ),
                      const SizedBox(height: 8),
                      _MethodOptionCard(
                        title: 'Antar ke Rumah',
                        subtitle: 'Petugas mengantarkan cucian ke alamat Anda.',
                        icon: Icons.local_shipping_outlined,
                        selected: _receiptMethod == 'Antar ke Rumah',
                        onTap: () => _selectReceiptMethod('Antar ke Rumah'),
                      ),
                    ],
                  ),
                ),
                if (_showMethodValidation && _receiptMethod == null)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Pilih satu cara menerima cucian selesai.',
                        style: TextStyle(color: Colors.redAccent, fontSize: 11),
                      ),
                    ),
                  ),
                if (_receiptMethod == 'Antar ke Rumah') ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F7FF),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.info_outline_rounded, color: blue, size: 18),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Pengantaran menggunakan data pelanggan di atas.',
                            style: TextStyle(color: muted, fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                TextFormField(
                  controller: _notes,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Catatan pesanan (opsional)',
                    hintText: 'Contoh: pisahkan pakaian putih',
                    prefixIcon: Icon(Icons.notes_outlined),
                  ),
                ),
                const SizedBox(height: 12),
                const _PaymentInstruction(
                  title: 'Biaya dihitung setelah penimbangan',
                  detail:
                      'Petugas akan memasukkan berat aktual dan biaya '
                      'layanan. Anda akan menerima konfirmasi biaya sebelum '
                      'pengerjaan dimulai.',
                ),
              ],
            ),
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Batal'),
      ),
      ElevatedButton.icon(
        onPressed: _showCheckoutReview,
        icon: const Icon(Icons.check_circle_outline, size: 17),
        label: const Text('Buat Pesanan'),
      ),
    ],
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 9),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: navy,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 3),
        Text(subtitle, style: const TextStyle(color: muted, fontSize: 11)),
      ],
    ),
  );
}

class _MethodOptionCard extends StatelessWidget {
  const _MethodOptionCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(12),
    child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: selected ? const Color(0xFFF1F7FF) : const Color(0xFFFCFDFE),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: selected ? blue : const Color(0xFFE6EBF2),
          width: selected ? 1.5 : 1,
        ),
      ),
      child: Row(
        children: [
          Icon(icon, color: selected ? blue : muted),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: navy,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: const TextStyle(color: muted, fontSize: 11),
                ),
              ],
            ),
          ),
          Radio<String>(value: title, activeColor: blue),
        ],
      ),
    ),
  );
}

class _PaymentInstruction extends StatelessWidget {
  const _PaymentInstruction({required this.title, required this.detail});
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFFF4F7FB),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: navy,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 5),
        SelectableText(
          detail,
          style: const TextStyle(
            color: Color(0xFF52657D),
            fontSize: 12,
            height: 1.5,
          ),
        ),
      ],
    ),
  );
}

class _OrderDialog extends StatefulWidget {
  const _OrderDialog({
    required this.customers,
    required this.services,
    required this.existingIds,
  });
  final List<LaundryCustomer> customers;
  final List<LaundryService> services;
  final Set<String> existingIds;
  @override
  State<_OrderDialog> createState() => _OrderDialogState();
}

class _OrderDialogState extends State<_OrderDialog> {
  final _form = GlobalKey<FormState>();
  final _quantity = TextEditingController(text: '1');
  final _notes = TextEditingController();
  final _pickupNotes = TextEditingController();
  final _deliveryFee = TextEditingController(text: '0');
  late LaundryCustomer _customer = widget.customers.first;
  late LaundryService _service = widget.services.first;
  late final _address = TextEditingController(
    text: widget.customers.first.address,
  );
  String _handoverMethod = 'Antar Sendiri ke Laundry';
  String _receiptMethod = 'Ambil Sendiri di Laundry';

  double get _parsedQuantity =>
      double.tryParse(_quantity.text.replaceAll(',', '.')) ?? 0;
  int get _total => (_service.price * _parsedQuantity).round();
  int get _deliveryFeeValue => int.tryParse(_deliveryFee.text) ?? 0;
  int get _grandTotal =>
      _total + (_receiptMethod == 'Antar ke Rumah' ? _deliveryFeeValue : 0);

  @override
  void dispose() {
    _quantity.dispose();
    _notes.dispose();
    _pickupNotes.dispose();
    _deliveryFee.dispose();
    _address.dispose();
    super.dispose();
  }

  String _newId() {
    final now = DateTime.now();
    final date =
        '${now.year}${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}';
    var id = 'LS-$date-${now.millisecondsSinceEpoch % 1000000}';
    var suffix = 1;
    while (widget.existingIds.contains(id)) {
      id = 'LS-$date-${now.millisecondsSinceEpoch % 1000000}-$suffix';
      suffix++;
    }
    return id;
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Transaksi penerimaan laundry'),
    content: SizedBox(
      width: 500,
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<LaundryCustomer>(
                initialValue: _customer,
                decoration: const InputDecoration(labelText: 'Pelanggan'),
                items: widget.customers
                    .map(
                      (customer) => DropdownMenuItem(
                        value: customer,
                        child: Text('${customer.name} · ${customer.phone}'),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) {
                    setState(() {
                      _customer = value;
                      _address.text = value.address;
                    });
                  }
                },
              ),
              const SizedBox(height: 11),
              DropdownButtonFormField<String>(
                initialValue: _handoverMethod,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Cara menyerahkan pakaian',
                ),
                items: const ['Jemput ke Rumah', 'Antar Sendiri ke Laundry']
                    .map(
                      (method) =>
                          DropdownMenuItem(value: method, child: Text(method)),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) {
                    setState(() => _handoverMethod = value);
                  }
                },
              ),
              const SizedBox(height: 11),
              DropdownButtonFormField<String>(
                initialValue: _receiptMethod,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Cara menerima pakaian selesai',
                ),
                items: const ['Antar ke Rumah', 'Ambil Sendiri di Laundry']
                    .map(
                      (method) =>
                          DropdownMenuItem(value: method, child: Text(method)),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) {
                    setState(() => _receiptMethod = value);
                  }
                },
              ),
              const SizedBox(height: 11),
              if (_handoverMethod == 'Jemput ke Rumah' ||
                  _receiptMethod == 'Antar ke Rumah') ...[
                TextFormField(
                  controller: _address,
                  decoration: InputDecoration(
                    labelText: _handoverMethod == 'Jemput ke Rumah'
                        ? 'Alamat lengkap penjemputan'
                        : 'Alamat pengantaran',
                  ),
                  maxLines: 2,
                  validator: _required,
                ),
                const SizedBox(height: 11),
              ],
              if (_handoverMethod == 'Jemput ke Rumah') ...[
                TextFormField(
                  controller: _pickupNotes,
                  decoration: const InputDecoration(
                    labelText: 'Catatan lokasi penjemputan',
                  ),
                  maxLines: 2,
                ),
                const SizedBox(height: 11),
              ],
              if (_receiptMethod == 'Antar ke Rumah') ...[
                TextFormField(
                  controller: _deliveryFee,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Biaya antar',
                    prefixText: 'Rp ',
                  ),
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return 'Masukkan biaya antar, gunakan 0 jika gratis.';
                    }
                    return null;
                  },
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 11),
              ],
              DropdownButtonFormField<LaundryService>(
                initialValue: _service,
                decoration: const InputDecoration(labelText: 'Jenis layanan'),
                items: widget.services
                    .map(
                      (service) => DropdownMenuItem(
                        value: service,
                        child: Text(
                          '${service.name} · ${formatRupiah(service.price)}/${service.unit}',
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) setState(() => _service = value);
                },
              ),
              const SizedBox(height: 11),
              TextFormField(
                controller: _quantity,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                decoration: InputDecoration(
                  labelText: 'Berat / jumlah',
                  suffixText: _service.unit,
                ),
                onChanged: (_) => setState(() {}),
                validator: (value) {
                  final amount = double.tryParse(
                    (value ?? '').replaceAll(',', '.'),
                  );
                  if (amount == null || amount <= 0) {
                    return 'Masukkan jumlah yang lebih besar dari 0.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 11),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: paleBlue,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Total biaya',
                        style: TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      formatRupiah(_grandTotal),
                      style: const TextStyle(
                        color: navy,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 11),
              const _SummaryLine(
                label: 'Metode pembayaran',
                value: 'Tunai',
                icon: Icons.payments_outlined,
              ),
              const SizedBox(height: 7),
              const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Pelanggan dapat memilih QRIS saat checkout; pembayaran '
                  'akan diverifikasi otomatis oleh Midtrans.',
                  style: TextStyle(color: muted, fontSize: 11),
                ),
              ),
              const SizedBox(height: 11),
              TextFormField(
                controller: _notes,
                decoration: const InputDecoration(
                  labelText: 'Catatan khusus',
                  hintText: 'Contoh: pisahkan pakaian putih',
                ),
                maxLines: 2,
              ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Batal'),
      ),
      ElevatedButton(
        onPressed: () {
          if (!_form.currentState!.validate()) return;
          final quantity = double.parse(_quantity.text.replaceAll(',', '.'));
          final total =
              (_service.price * quantity).round() +
              (_receiptMethod == 'Antar ke Rumah' ? _deliveryFeeValue : 0);
          final receivedAt = DateTime.now();
          Navigator.pop(
            context,
            LaundryOrder(
              id: _newId(),
              customerId: _customer.id,
              customerName: _customer.name,
              phone: _customer.phone,
              address: _address.text.trim(),
              handoverMethod: _handoverMethod,
              pickupAddress: _handoverMethod == 'Jemput ke Rumah'
                  ? _address.text.trim()
                  : '',
              pickupNotes: _handoverMethod == 'Jemput ke Rumah'
                  ? _pickupNotes.text.trim()
                  : '',
              receiptMethod: _receiptMethod,
              deliveryAddress: _receiptMethod == 'Antar ke Rumah'
                  ? _address.text.trim()
                  : '',
              deliveryFee: _receiptMethod == 'Antar ke Rumah'
                  ? _deliveryFeeValue
                  : 0,
              serviceName: _service.name,
              quantity: quantity,
              unit: _service.unit,
              price: _service.price,
              total: total,
              paid: 0,
              paymentMethod: 'Tunai',
              status: 'Menunggu Konfirmasi',
              receivedAt: receivedAt,
              notes: _notes.text.trim(),
              payments: const [],
            ),
          );
        },
        child: const Text('Simpan transaksi'),
      ),
    ],
  );
}

class _CustomerPaymentSelection {
  const _CustomerPaymentSelection({
    required this.method,
    this.proofBase64,
    this.proofName,
  });

  final String method;
  final String? proofBase64;
  final String? proofName;
}

class _CustomerPaymentDialog extends StatefulWidget {
  const _CustomerPaymentDialog({
    required this.order,
    required this.storage,
    required this.firebaseServices,
  });

  final LaundryOrder order;
  final LaundryStorage storage;
  final FirebaseServices? firebaseServices;

  @override
  State<_CustomerPaymentDialog> createState() => _CustomerPaymentDialogState();
}

class _CustomerPaymentDialogState extends State<_CustomerPaymentDialog> {
  String _method = 'Tunai';
  Uint8List? _qrisBytes;
  String? _qrisUrl;
  Uint8List? _proofBytes;
  String? _proofName;
  bool _loadingQris = true;
  String? _qrisError;

  bool get _qrisEnabled =>
      _qrisBytes != null || (_qrisUrl != null && _qrisUrl!.isNotEmpty);

  @override
  void initState() {
    super.initState();
    _loadQris();
  }

  Future<void> _loadQris() async {
    try {
      if (widget.firebaseServices == null) {
        final image = await widget.storage.loadLocalQris();
        if (!mounted) return;
        setState(() {
          _qrisBytes = image?.bytes;
          _loadingQris = false;
        });
        return;
      }
      final image = await widget.firebaseServices!.getQrisImage();
      if (!mounted) return;
      setState(() {
        _qrisUrl = image?.downloadUrl;
        _loadingQris = false;
      });
    } on FirebaseException catch (error) {
      if (!mounted) return;
      setState(() {
        _qrisError = error.message ?? error.code;
        _loadingQris = false;
      });
    } on FormatException catch (error) {
      if (!mounted) return;
      setState(() {
        _qrisError = error.message;
        _loadingQris = false;
      });
    }
  }

  Future<void> _pickProof() async {
    final files = await FilePicker.pickFiles(type: FileType.image);
    if (files.isEmpty) return;
    final file = files.single;
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty || bytes.length > 5 * 1024 * 1024) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Bukti pembayaran maksimal 5 MB.')),
      );
      return;
    }
    setState(() {
      _proofBytes = bytes;
      _proofName = file.name;
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    title: const Text('Pembayaran pesanan'),
    content: SizedBox(
      width: 470,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.55,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _SummaryLine(
                label: 'No. pesanan',
                value: widget.order.id,
                icon: Icons.receipt_long_outlined,
              ),
              const SizedBox(height: 10),
              _SummaryLine(
                label: 'Sisa pembayaran',
                value: formatRupiah(widget.order.balance),
                icon: Icons.payments_outlined,
              ),
              const SizedBox(height: 10),
              _SummaryLine(
                label: 'Status pembayaran',
                value: widget.order.paymentStatus,
                icon: Icons.info_outline,
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: _method,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Metode pembayaran',
                ),
                items: const ['Tunai', 'QRIS']
                    .map(
                      (method) => DropdownMenuItem(
                        value: method,
                        enabled: method != 'QRIS' || _qrisEnabled,
                        child: Text(method),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) setState(() => _method = value);
                },
              ),
              if (_method == 'Tunai') ...[
                const SizedBox(height: 11),
                const _PaymentInstruction(
                  title: 'Bayar di tempat',
                  detail:
                      'Pembayaran dilakukan langsung di kasir. Status '
                      'berubah menjadi Lunas setelah admin mengonfirmasi '
                      'uang diterima.',
                ),
              ],
              if (_loadingQris)
                const Padding(
                  padding: EdgeInsets.only(top: 10),
                  child: LinearProgressIndicator(),
                ),
              if (!_loadingQris && !_qrisEnabled) ...[
                const SizedBox(height: 8),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'QRIS aktif belum tersedia dari admin.',
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                ),
              ],
              if (_qrisError != null) ...[
                const SizedBox(height: 8),
                Text(
                  'QRIS tidak dapat dimuat: $_qrisError',
                  style: const TextStyle(color: Colors.redAccent, fontSize: 11),
                ),
              ],
              if (_method == 'QRIS' && _qrisEnabled) ...[
                const SizedBox(height: 11),
                _QrisPreview(
                  image: _qrisBytes != null
                      ? Image.memory(_qrisBytes!, fit: BoxFit.contain)
                      : Image.network(_qrisUrl!, fit: BoxFit.contain),
                  label: 'QRIS aktif',
                ),
                const SizedBox(height: 10),
                const _PaymentInstruction(
                  title: 'Pindai dan unggah bukti',
                  detail:
                      'Pindai QRIS untuk membayar, lalu unggah bukti pembayaran '
                      'agar admin dapat memverifikasi.',
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _pickProof,
                  icon: const Icon(Icons.upload_file_outlined, size: 17),
                  label: Text(
                    _proofBytes == null
                        ? 'Unggah bukti pembayaran'
                        : 'Ganti bukti pembayaran',
                  ),
                ),
                if (_proofBytes != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _proofName ?? 'Bukti pembayaran',
                    style: const TextStyle(color: muted, fontSize: 11),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Batal'),
      ),
      ElevatedButton(
        onPressed: _method == 'Tunai'
            ? () => Navigator.pop(
                context,
                const _CustomerPaymentSelection(method: 'Tunai'),
              )
            : !_qrisEnabled || _proofBytes == null
            ? null
            : () {
                Navigator.pop(
                  context,
                  _CustomerPaymentSelection(
                    method: 'QRIS',
                    proofBase64: base64Encode(_proofBytes!),
                    proofName: _proofName,
                  ),
                );
              },
        child: Text(
          _method == 'Tunai' ? 'Pilih bayar tunai' : 'Kirim bukti pembayaran',
        ),
      ),
    ],
  );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.icon, required this.message});
  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 25),
    child: Center(
      child: Column(
        children: [
          Icon(icon, size: 34, color: const Color(0xFFAFBCCB)),
          const SizedBox(height: 8),
          Text(
            message,
            style: const TextStyle(color: muted, fontSize: 12),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    ),
  );
}

class _ErrorPage extends StatelessWidget {
  const _ErrorPage({required this.error});
  final String error;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 40, color: Colors.redAccent),
            const SizedBox(height: 12),
            const Text(
              'Aplikasi gagal memuat data',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            SelectableText(error, textAlign: TextAlign.center),
          ],
        ),
      ),
    ),
  );
}

String? _required(String? value) =>
    value == null || value.trim().isEmpty ? 'Bagian ini wajib diisi.' : null;

String formatRupiah(int amount) {
  final digits = amount.abs().toString();
  final groups = <String>[];
  for (var end = digits.length; end > 0; end -= 3) {
    final start = end - 3 < 0 ? 0 : end - 3;
    groups.insert(0, digits.substring(start, end));
  }
  return '${amount < 0 ? '-' : ''}Rp ${groups.join('.')}';
}

String compactRupiah(int amount) {
  if (amount >= 1000000) return ' ${(amount / 1000000).toStringAsFixed(1)}jt';
  if (amount >= 1000) return '${(amount / 1000).toStringAsFixed(0)}rb';
  return '$amount';
}

String formatDate(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/'
    '${date.month.toString().padLeft(2, '0')}/${date.year}';

String formatDateTime(DateTime date) =>
    '${formatDate(date)} '
    '${date.hour.toString().padLeft(2, '0')}:'
    '${date.minute.toString().padLeft(2, '0')}';

String formatQuantity(double quantity) => quantity == quantity.roundToDouble()
    ? quantity.toInt().toString()
    : quantity.toStringAsFixed(1).replaceAll('.', ',');

class _RevenueEntry {
  const _RevenueEntry({required this.paidAt, required this.amount});

  final DateTime paidAt;
  final int amount;
}

List<_RevenueEntry> _revenueEntries(LaundryOrder order) {
  final entries = order.payments
      .where((payment) => payment.status == 'Lunas')
      .map(
        (payment) =>
            _RevenueEntry(paidAt: payment.paidAt, amount: payment.amount),
      )
      .toList();
  final recordedAmount = entries.fold<int>(
    0,
    (total, entry) => total + entry.amount,
  );
  final legacyAmount = order.paid - recordedAmount;
  if (legacyAmount > 0) {
    entries.add(_RevenueEntry(paidAt: order.receivedAt, amount: legacyAmount));
  }
  entries.sort((a, b) => a.paidAt.compareTo(b.paidAt));

  var remaining = order.total;
  final revenue = <_RevenueEntry>[];
  for (final entry in entries) {
    if (remaining <= 0) break;
    final amount = entry.amount < remaining ? entry.amount : remaining;
    if (amount > 0) {
      revenue.add(_RevenueEntry(paidAt: entry.paidAt, amount: amount));
      remaining -= amount;
    }
  }
  return revenue;
}

DateTime _calendarDate(DateTime date) =>
    DateTime(date.year, date.month, date.day);

bool _sameCalendarDate(DateTime first, DateTime second) =>
    first.year == second.year &&
    first.month == second.month &&
    first.day == second.day;

int _sumRevenue(List<_RevenueEntry> entries, DateTime start, DateTime end) =>
    entries
        .where(
          (entry) =>
              !entry.paidAt.isBefore(start) && entry.paidAt.isBefore(end),
        )
        .fold<int>(0, (total, entry) => total + entry.amount);

void _showReceipt(BuildContext context, LaundryOrder order, LaundryData data) {
  if (!order.isFinalReceiptEligible) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Nota hanya tersedia setelah pesanan selesai dan pembayaran lunas.',
        ),
      ),
    );
    return;
  }
  showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.receipt_long_rounded, color: blue),
          const SizedBox(width: 9),
          Expanded(child: Text(data.businessName)),
        ],
      ),
      content: SizedBox(
        width: 410,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${data.businessAddress}\n${data.businessPhone}',
                style: const TextStyle(color: muted, fontSize: 12, height: 1.5),
              ),
              const Divider(height: 24),
              _ReceiptLine(label: 'No. transaksi', value: order.id),
              _ReceiptLine(
                label: 'Tanggal',
                value: formatDate(order.receivedAt),
              ),
              _ReceiptLine(label: 'Pelanggan', value: order.customerName),
              _ReceiptLine(label: 'Telepon', value: order.phone),
              _ReceiptLine(
                label: 'Metode penyerahan',
                value: order.handoverMethod,
              ),
              if (order.isPickupHandover)
                _ReceiptLine(
                  label: 'Alamat penjemputan',
                  value: order.effectivePickupAddress,
                ),
              if (order.isPickupHandover &&
                  order.pickupRecipientName.isNotEmpty)
                _ReceiptLine(
                  label: 'Penerima penjemputan',
                  value: order.pickupRecipientName,
                ),
              if (order.isPickupHandover && order.pickupNotes.isNotEmpty)
                _ReceiptLine(label: 'Catatan lokasi', value: order.pickupNotes),
              _ReceiptLine(
                label: 'Metode penerimaan',
                value: order.receiptMethod,
              ),
              if (order.isHomeDelivery)
                _ReceiptLine(
                  label: 'Alamat pengantaran',
                  value: order.effectiveDeliveryAddress,
                ),
              if (order.isHomeDelivery &&
                  order.deliveryRecipientName.isNotEmpty)
                _ReceiptLine(
                  label: 'Penerima pengantaran',
                  value:
                      '${order.deliveryRecipientName}'
                      '${order.deliveryPhone.isEmpty ? '' : ' · ${order.deliveryPhone}'}',
                ),
              if (order.isHomeDelivery)
                _ReceiptLine(
                  label: 'Biaya antar',
                  value: order.deliveryFee == 0
                      ? 'Gratis'
                      : formatRupiah(order.deliveryFee),
                ),
              _ReceiptLine(label: 'Layanan', value: order.serviceName),
              _ReceiptLine(
                label: 'Jumlah',
                value: '${formatQuantity(order.quantity)} ${order.unit}',
              ),
              _ReceiptLine(
                label: 'Harga satuan',
                value: '${formatRupiah(order.price)} / ${order.unit}',
              ),
              if (order.handoverDate != null)
                _ReceiptLine(
                  label: 'Tanggal penyerahan',
                  value: formatDate(order.handoverDate!),
                ),
              _ReceiptLine(label: 'Status pengerjaan', value: order.status),
              if (_isFinalStatus(order.status))
                _ReceiptLine(
                  label: 'Tanggal selesai',
                  value: order.pickedAt == null
                      ? 'Belum tercatat'
                      : formatDate(order.pickedAt!),
                ),
              _ReceiptLine(
                label: 'Metode pembayaran',
                value: order.paymentMethod,
              ),
              const Divider(height: 22),
              _ReceiptLine(
                label: 'Total biaya',
                value: formatRupiah(order.total),
                bold: true,
              ),
              _ReceiptLine(label: 'Dibayar', value: formatRupiah(order.paid)),
              _ReceiptLine(
                label: 'Sisa tagihan',
                value: formatRupiah(order.balance),
              ),
              if (order.change > 0)
                _ReceiptLine(
                  label: 'Uang kembalian',
                  value: formatRupiah(order.change),
                ),
              _ReceiptLine(
                label: 'Status pembayaran',
                value: order.paymentStatus,
              ),
              if (order.payments.isNotEmpty) ...[
                const Divider(height: 22),
                const Text(
                  'Riwayat pembayaran',
                  style: TextStyle(
                    color: navy,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                ...order.payments.map(
                  (payment) => Column(
                    children: [
                      _ReceiptLine(
                        label:
                            '${payment.method} · ${payment.status} · '
                            '${formatDate(payment.paidAt)}',
                        value: formatRupiah(payment.amount),
                      ),
                      if (payment.proofBase64 != null)
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 140),
                          child: Image.memory(
                            base64Decode(payment.proofBase64!),
                            fit: BoxFit.contain,
                          ),
                        ),
                      if (payment.rejectionReason != null)
                        _ReceiptLine(
                          label: 'Alasan penolakan',
                          value: payment.rejectionReason!,
                        ),
                    ],
                  ),
                ),
              ],
              if (order.notes.isNotEmpty)
                _ReceiptLine(label: 'Catatan', value: order.notes),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () async {
            await Clipboard.setData(
              ClipboardData(
                text:
                    '${data.businessName}\n'
                    'Nota: ${order.id}\n'
                    'Pelanggan: ${order.customerName}\n'
                    'Layanan: ${order.serviceName}\n'
                    'Status: ${order.status}\n'
                    'Pembayaran: ${order.paymentStatus}\n'
                    'Total: ${formatRupiah(order.total)}\n'
                    'Dibayar: ${formatRupiah(order.paid)}\n'
                    'Sisa: ${formatRupiah(order.balance)}',
              ),
            );
            if (context.mounted) {
              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Ringkasan nota disalin.')),
              );
            }
          },
          child: const Text('Salin nota'),
        ),
        OutlinedButton.icon(
          onPressed: () async {
            try {
              await _printReceipt(order, data);
            } on PlatformException catch (error) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Nota tidak dapat dicetak: '
                      '${error.message ?? error.code}',
                    ),
                  ),
                );
              }
            }
          },
          icon: const Icon(Icons.print_outlined, size: 17),
          label: const Text('Cetak nota'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Tutup'),
        ),
      ],
    ),
  );
}

Future<void> _printReceipt(LaundryOrder order, LaundryData data) async {
  if (!order.isFinalReceiptEligible) {
    throw PlatformException(
      code: 'receipt-unavailable',
      message:
          'Nota hanya tersedia setelah pesanan selesai dan pembayaran lunas.',
    );
  }
  final document = pw.Document();
  document.addPage(
    pw.MultiPage(
      build: (context) => [
        pw.Text(
          data.businessName,
          style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold),
        ),
        if (data.businessAddress.isNotEmpty) pw.Text(data.businessAddress),
        if (data.businessPhone.isNotEmpty) pw.Text(data.businessPhone),
        pw.SizedBox(height: 12),
        pw.Divider(),
        _pdfReceiptLine('No. transaksi', order.id),
        _pdfReceiptLine('Tanggal', formatDate(order.receivedAt)),
        _pdfReceiptLine('Pelanggan', order.customerName),
        _pdfReceiptLine('Telepon', order.phone),
        _pdfReceiptLine('Metode penyerahan', order.handoverMethod),
        if (order.isPickupHandover)
          _pdfReceiptLine('Alamat penjemputan', order.effectivePickupAddress),
        if (order.isPickupHandover && order.pickupRecipientName.isNotEmpty)
          _pdfReceiptLine('Penerima penjemputan', order.pickupRecipientName),
        if (order.isPickupHandover && order.pickupNotes.isNotEmpty)
          _pdfReceiptLine('Catatan lokasi', order.pickupNotes),
        _pdfReceiptLine('Metode penerimaan', order.receiptMethod),
        if (order.isHomeDelivery)
          _pdfReceiptLine('Alamat pengantaran', order.effectiveDeliveryAddress),
        if (order.isHomeDelivery && order.deliveryRecipientName.isNotEmpty)
          _pdfReceiptLine(
            'Penerima pengantaran',
            '${order.deliveryRecipientName}'
                '${order.deliveryPhone.isEmpty ? '' : ' · ${order.deliveryPhone}'}',
          ),
        if (order.isHomeDelivery)
          _pdfReceiptLine(
            'Biaya antar',
            order.deliveryFee == 0 ? 'Gratis' : formatRupiah(order.deliveryFee),
          ),
        _pdfReceiptLine('Layanan', order.serviceName),
        _pdfReceiptLine(
          'Jumlah',
          '${formatQuantity(order.quantity)} ${order.unit}',
        ),
        _pdfReceiptLine(
          'Harga satuan',
          '${formatRupiah(order.price)} / ${order.unit}',
        ),
        if (order.handoverDate != null)
          _pdfReceiptLine(
            'Tanggal penyerahan',
            formatDate(order.handoverDate!),
          ),
        _pdfReceiptLine('Status pengerjaan', order.status),
        if (_isFinalStatus(order.status))
          _pdfReceiptLine(
            'Tanggal selesai',
            order.pickedAt == null
                ? 'Belum tercatat'
                : formatDate(order.pickedAt!),
          ),
        _pdfReceiptLine('Metode pembayaran', order.paymentMethod),
        pw.Divider(),
        _pdfReceiptLine('Total biaya', formatRupiah(order.total), bold: true),
        _pdfReceiptLine('Dibayar', formatRupiah(order.paid)),
        _pdfReceiptLine('Sisa tagihan', formatRupiah(order.balance)),
        if (order.change > 0)
          _pdfReceiptLine('Uang kembalian', formatRupiah(order.change)),
        _pdfReceiptLine('Status pembayaran', order.paymentStatus),
        if (order.payments.isNotEmpty) ...[
          pw.SizedBox(height: 12),
          pw.Text(
            'Riwayat pembayaran',
            style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
          ),
          ...order.payments.map(
            (payment) => _pdfReceiptLine(
              '${payment.method} · ${payment.status} · '
              '${formatDate(payment.paidAt)}',
              formatRupiah(payment.amount),
            ),
          ),
        ],
        if (order.notes.isNotEmpty) ...[
          pw.SizedBox(height: 10),
          _pdfReceiptLine('Catatan', order.notes),
        ],
      ],
    ),
  );
  await Printing.layoutPdf(
    name: 'Nota-${order.id}.pdf',
    onLayout: (_) => document.save(),
  );
}

pw.Widget _pdfReceiptLine(String label, String value, {bool bold = false}) =>
    pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 4),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(child: pw.Text(label)),
          pw.SizedBox(width: 14),
          pw.Flexible(
            child: pw.Text(
              value,
              textAlign: pw.TextAlign.right,
              style: pw.TextStyle(
                fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
              ),
            ),
          ),
        ],
      ),
    );

class _ReceiptLine extends StatelessWidget {
  const _ReceiptLine({
    required this.label,
    required this.value,
    this.bold = false,
  });
  final String label;
  final String value;
  final bool bold;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(color: muted, fontSize: 12),
          ),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              color: navy,
              fontSize: 12,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ],
    ),
  );
}
