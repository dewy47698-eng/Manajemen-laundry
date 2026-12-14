import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_application_1/laundry_models.dart';
import 'package:flutter_application_1/laundry_storage.dart';
import 'package:flutter_application_1/main.dart';

LaundryOrder testOrder({
  required String id,
  required String customerId,
  required String customerName,
  required int total,
  int paid = 0,
}) => LaundryOrder(
  id: id,
  customerId: customerId,
  customerName: customerName,
  phone: '0800000000',
  address: 'Alamat uji',
  serviceName: 'Cuci Kering',
  quantity: 1,
  unit: 'kg',
  price: total,
  total: total,
  paid: paid,
  paymentMethod: 'Tunai',
  status: 'Dalam pengerjaan',
  receivedAt: DateTime(2026, 12, 8),
  notes: '',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('partial payments remain unpaid and payment history is retained', () {
    final order =
        testOrder(
          id: 'LS-PARTIAL',
          customerId: 'PLG-PARTIAL',
          customerName: 'Pelanggan Sebagian',
          total: 10000,
        ).copyWith(
          paid: 4000,
          paymentMethod: 'Tunai',
          payments: [
            LaundryPayment(
              amount: 4000,
              method: 'Tunai',
              paidAt: DateTime(2026, 12, 10, 10),
              status: 'Lunas',
            ),
          ],
        );

    expect(order.balance, 6000);
    expect(order.paymentStatus, 'Belum Dibayar');
    expect(order.payments, hasLength(1));
  });

  test('final receipt requires completed work and full payment', () {
    final order = testOrder(
      id: 'LS-NOTA',
      customerId: 'PLG-NOTA',
      customerName: 'Pelanggan Nota',
      total: 10000,
    );

    expect(order.isFinalReceiptEligible, isFalse);
    expect(
      order.copyWith(status: 'Selesai', paid: 10000).isFinalReceiptEligible,
      isTrue,
    );
    expect(
      order.copyWith(status: 'Selesai', paid: 5000).isFinalReceiptEligible,
      isFalse,
    );
    expect(
      order
          .copyWith(status: 'Selesai', paid: 10000)
          .copyWith(status: 'Sedang Diproses')
          .isFinalReceiptEligible,
      isFalse,
    );
  });

  test('pickup and delivery details survive serialization', () {
    final order =
        testOrder(
          id: 'LS-LAYANAN',
          customerId: 'PLG-LAYANAN',
          customerName: 'Pelanggan Layanan',
          total: 25000,
        ).copyWith(
          handoverMethod: 'Jemput ke Rumah',
          pickupAddress: 'Jl. Mawar No. 8',
          pickupNotes: 'Pagar hijau',
          receiptMethod: 'Antar ke Rumah',
          deliveryAddress: 'Jl. Mawar No. 8',
          deliveryFee: 5000,
          status: 'Selesai',
        );

    final restored = LaundryOrder.fromJson(order.toJson());

    expect(restored.handoverMethod, 'Jemput ke Rumah');
    expect(restored.pickupAddress, 'Jl. Mawar No. 8');
    expect(restored.pickupNotes, 'Pagar hijau');
    expect(restored.receiptMethod, 'Antar ke Rumah');
    expect(restored.deliveryAddress, 'Jl. Mawar No. 8');
    expect(restored.deliveryFee, 5000);
    expect(restored.status, 'Selesai');
    expect(order.toJson()['metode_penyerahan'], 'jemput_rumah');
    expect(order.toJson()['metode_penerimaan'], 'antar_rumah');
  });

  testWidgets('rejects invalid credentials and opens dashboard for admin', (
    tester,
  ) async {
    await tester.pumpWidget(const LaundryApp());
    await tester.pumpAndSettle();

    expect(find.textContaining('Kasir'), findsNothing);
    await tester.enterText(find.byType(TextField).at(0), 'wrong');
    await tester.enterText(find.byType(TextField).at(1), 'password');
    await tester.tap(find.byKey(const ValueKey('loginButton')));
    await tester.pumpAndSettle();
    expect(find.text('Username atau password tidak sesuai.'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(0), 'admin');
    await tester.enterText(find.byType(TextField).at(1), 'admin123');
    await tester.tap(find.byKey(const ValueKey('loginButton')));
    await tester.pumpAndSettle();

    expect(find.text('Selamat pagi ☀️'), findsOneWidget);
    expect(find.text('Total pesanan'), findsOneWidget);
    expect(find.text('Transaksi'), findsNothing);
    expect(find.text('Pendapatan harian'), findsOneWidget);
    expect(find.text('Ringkasan usaha'), findsOneWidget);
    expect(find.text('Pesanan terbaru'), findsNothing);

    await tester.tap(find.text('Pesanan & Pelanggan').last);
    await tester.pumpAndSettle();
    expect(find.text('Daftar Pesanan'), findsWidgets);
    expect(find.text('Cari nama, nomor nota, atau telepon'), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<String>), findsOneWidget);
  });

  testWidgets('cashier credentials are rejected', (tester) async {
    await tester.pumpWidget(const LaundryApp());
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(0), 'kasir');
    await tester.enterText(find.byType(TextField).at(1), 'kasir123');
    await tester.tap(find.byKey(const ValueKey('loginButton')));
    await tester.pumpAndSettle();

    expect(find.text('Username atau password tidak sesuai.'), findsOneWidget);
  });

  testWidgets('admin can use local QRIS settings without Firebase', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(const LaundryApp());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'admin');
    await tester.enterText(find.byType(TextField).at(1), 'admin123');
    await tester.tap(find.byKey(const ValueKey('loginButton')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Pengaturan Pembayaran'));
    await tester.pumpAndSettle();

    expect(find.text('QRIS Bersih Laundry'), findsOneWidget);
    expect(
      find.text('Mode lokal menyimpan QRIS hanya di perangkat ini.'),
      findsOneWidget,
    );
    final uploadButton = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Upload QRIS'),
    );
    expect(uploadButton.onPressed, isNotNull);
    final saveButton = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Simpan QRIS'),
    );
    expect(saveButton.onPressed, isNull);
  });

  test('persists and removes a local QRIS image', () async {
    final storage = await LaundryStorage.open();
    final bytes = base64Decode('iVBORw0KGgo=');
    await storage.saveLocalQris(
      bytes: bytes,
      fileName: 'qris.png',
      contentType: 'image/png',
    );

    final saved = await (await LaundryStorage.open()).loadLocalQris();
    expect(saved?.bytes, bytes);
    expect(saved?.fileName, 'qris.png');
    expect(saved?.contentType, 'image/png');

    await storage.deleteLocalQris();
    expect(await storage.loadLocalQris(), isNull);
  });

  testWidgets('customer only sees their orders and cannot manage them', (
    tester,
  ) async {
    await tester.pumpWidget(const LaundryApp());
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(0), 'pelanggan');
    await tester.enterText(find.byType(TextField).at(1), 'pelanggan123');
    await tester.tap(find.byKey(const ValueKey('loginButton')));
    await tester.pumpAndSettle();

    expect(find.text('Halo, Nadia Putri 👋'), findsOneWidget);
    expect(find.text('Bima Pratama'), findsNothing);
    expect(find.text('Pendapatan harian'), findsNothing);
    expect(find.text('Ringkasan usaha'), findsNothing);
    expect(find.text('Pesanan terbaru'), findsNothing);
    expect(find.text('Pesanan selesai'), findsWidgets);
    expect(find.text('Pesanan selesai'), findsWidgets);
    expect(
      find.text('Belum ada cucian yang siap diambil atau diantar'),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('Logout'));
    await tester.pumpAndSettle();
    expect(find.text('Apakah Anda yakin ingin keluar?'), findsOneWidget);
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    expect(find.text('Halo, Nadia Putri 👋'), findsOneWidget);

    await tester.tap(find.byTooltip('Logout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ya, Logout'));
    await tester.pumpAndSettle();
    expect(find.text('Masuk ke aplikasi'), findsOneWidget);
  });

  testWidgets('combined admin page shows linked order and customer tabs', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = await LaundryStorage.open();
    final data = await storage.load();
    const customer = LaundryCustomer(
      id: 'PLG-TABS',
      name: 'Siti Uji',
      phone: '081234567890',
      address: 'Jl. Pengujian No. 1',
    );
    data.customers.add(customer);
    data.orders.add(
      testOrder(
        id: 'LS-20261208-TABS',
        customerId: customer.id,
        customerName: customer.name,
        total: 14000,
      ).copyWith(
        paid: 14000,
        status: 'Selesai',
        pickedAt: DateTime(2026, 12, 9, 16),
      ),
    );
    await storage.save(data);

    await tester.pumpWidget(const LaundryApp());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'admin');
    await tester.enterText(find.byType(TextField).at(1), 'admin123');
    await tester.tap(find.byKey(const ValueKey('loginButton')));
    await tester.pumpAndSettle();

    expect(find.text('Pesanan & Pelanggan'), findsOneWidget);
    expect(find.text('Pengambilan'), findsNothing);
    await tester.tap(find.text('Pesanan & Pelanggan').last);
    await tester.pumpAndSettle();
    expect(find.text('Daftar Pesanan'), findsWidgets);
    expect(find.textContaining('LS-20261208-TABS'), findsOneWidget);
    expect(find.text('Telepon: 0800000000'), findsOneWidget);
    expect(find.text('Masuk: 08/12/2026'), findsOneWidget);
    expect(find.text('Estimasi selesai: 10/12/2026'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Lihat Nota').first);
    await tester.pumpAndSettle();
    expect(find.text('Cetak nota'), findsOneWidget);
    await tester.tap(find.text('Tutup').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Data Pelanggan').last);
    await tester.pumpAndSettle();
    expect(find.text('Siti Uji'), findsOneWidget);
    expect(find.text('1 pesanan'), findsOneWidget);
    await tester.tap(find.byType(PopupMenuButton<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Detail').last);
    await tester.pumpAndSettle();
    expect(find.text('Detail pelanggan'), findsOneWidget);
    expect(find.text('PLG-TABS'), findsNWidgets(2));
    expect(find.textContaining('LS-20261208-TABS'), findsOneWidget);
    await tester.tap(find.text('Tutup').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hapus').last);
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Pelanggan tidak dapat dihapus karena masih terhubung dengan pesanan.',
      ),
      findsOneWidget,
    );
    final saved = await (await LaundryStorage.open()).load();
    expect(saved.customers.single.id, customer.id);
    expect(saved.orders.single.customerId, customer.id);
  });

  testWidgets('combined page remains usable on a phone-sized screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(const LaundryApp());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'admin');
    await tester.enterText(find.byType(TextField).at(1), 'admin123');
    await tester.tap(find.byKey(const ValueKey('loginButton')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Pesanan & Pelanggan').last);
    await tester.pumpAndSettle();
    expect(find.text('Daftar Pesanan'), findsWidgets);
    await tester.tap(find.text('Data Pelanggan').last);
    await tester.pumpAndSettle();
    expect(find.text('Tambah pelanggan'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Lainnya').last);
    await tester.pumpAndSettle();
    expect(find.text('Pengaturan Pembayaran'), findsOneWidget);
    await tester.tap(find.text('Pengaturan').last);
    await tester.pumpAndSettle();
    expect(find.text('Pengaturan aplikasi'), findsOneWidget);
  });

  testWidgets('customer reviews, confirms, and persists an online order', (
    tester,
  ) async {
    await tester.pumpWidget(const LaundryApp());
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(0), 'pelanggan');
    await tester.enterText(find.byType(TextField).at(1), 'pelanggan123');
    await tester.tap(find.byKey(const ValueKey('loginButton')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Pesan Laundry'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pesan').first);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).at(0), 'Nadia Putri');
    await tester.enterText(find.byType(TextFormField).at(1), '081234567890');
    await tester.enterText(
      find.byType(TextFormField).at(2),
      'Jl. Pelanggan No. 1',
    );
    await tester.ensureVisible(find.text('Buat Pesanan'));
    await tester.tap(find.text('Buat Pesanan'));
    await tester.pumpAndSettle();
    expect(find.text('Pilih satu cara menyerahkan cucian.'), findsOneWidget);
    expect(
      find.text('Pilih satu cara menerima cucian selesai.'),
      findsOneWidget,
    );

    final pickupOption = find
        .ancestor(
          of: find.text('Jemput ke Rumah').last,
          matching: find.byType(InkWell),
        )
        .last;
    final dialogScroll = find
        .descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(SingleChildScrollView),
        )
        .first;
    await tester.dragUntilVisible(
      pickupOption,
      dialogScroll,
      const Offset(0, -220),
    );
    await tester.tap(pickupOption);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Nadia Putri');
    await tester.enterText(find.byType(TextFormField).at(1), '081234567890');
    await tester.enterText(
      find.byType(TextFormField).at(2),
      'Jl. Pelanggan No. 1',
    );
    await tester.enterText(
      find.byType(TextFormField).at(3),
      'Pagar warna hijau',
    );
    await tester.ensureVisible(find.text('Antar ke Rumah').last);
    await tester.tap(find.text('Antar ke Rumah').last);
    await tester.pumpAndSettle();
    expect(find.text('Nama penerima'), findsNothing);
    expect(find.text('Nomor telepon penerima'), findsNothing);
    expect(find.text('Alamat pengantaran'), findsNothing);
    await tester.ensureVisible(find.text('Buat Pesanan'));
    await tester.tap(find.text('Buat Pesanan'));
    await tester.pumpAndSettle();
    expect(find.text('Periksa pesanan Anda'), findsOneWidget);
    expect(find.text('Dihitung setelah penimbangan'), findsOneWidget);

    await tester.tap(find.text('Konfirmasi pesanan'));
    await tester.pumpAndSettle();

    final data = await (await LaundryStorage.open()).load();
    final order = data.orders.first;
    expect(order.customerId, 'PLG-001');
    expect(order.serviceName, 'Cuci Kering');
    expect(order.quantity, 0);
    expect(order.total, 0);
    expect(order.paymentMethod, '');
    expect(order.paymentStatus, 'Belum Dibayar');
    expect(order.status, 'Menunggu Konfirmasi');
    expect(order.handoverMethod, 'Jemput ke Rumah');
    expect(order.pickupAddress, 'Jl. Pelanggan No. 1');
    expect(order.pickupNotes, 'Pagar warna hijau');
    expect(order.receiptMethod, 'Antar ke Rumah');
    expect(order.deliveryAddress, 'Jl. Pelanggan No. 1');
    expect(order.handoverMethodCode, 'jemput_rumah');
    expect(order.receiptMethodCode, 'antar_rumah');

    await tester.tap(find.text('Dashboard'));
    await tester.pumpAndSettle();
    expect(find.text('Pesanan selesai'), findsWidgets);
    expect(find.text('Pesanan selesai'), findsWidgets);
  });

  testWidgets('service cards show four services without estimated prices', (
    tester,
  ) async {
    await tester.pumpWidget(const LaundryApp());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'pelanggan');
    await tester.enterText(find.byType(TextField).at(1), 'pelanggan123');
    await tester.tap(find.byKey(const ValueKey('loginButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pesan Laundry'));
    await tester.pumpAndSettle();

    expect(find.text('Cuci Kering'), findsOneWidget);
    expect(find.text('Cuci Setrika'), findsOneWidget);
    expect(find.text('Setrika Saja'), findsOneWidget);
    expect(find.text('Express'), findsOneWidget);
    expect(find.text('Tanpa biaya awal'), findsNWidgets(4));
    expect(find.textContaining('Rp 7.000'), findsNothing);
    expect(find.textContaining('Rp 10.000'), findsNothing);
  });

  testWidgets('customer checkout uses profile and scrolls on a phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = await LaundryStorage.open();
    final data = await storage.load();
    data.customers.add(
      const LaundryCustomer(
        id: 'PLG-001',
        name: 'Nadia Putri',
        phone: '081234567890',
        address: 'Jl. Pelanggan No. 7',
      ),
    );
    await storage.save(data);

    await tester.pumpWidget(const LaundryApp());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'pelanggan');
    await tester.enterText(find.byType(TextField).at(1), 'pelanggan123');
    await tester.tap(find.byKey(const ValueKey('loginButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pesan Laundry'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Pesan').first);
    await tester.tap(find.text('Pesan').first);
    await tester.pumpAndSettle();

    final handoverOption = find
        .ancestor(
          of: find.text('Antar Sendiri ke Laundry').last,
          matching: find.byType(InkWell),
        )
        .last;
    final receiptOption = find
        .ancestor(
          of: find.text('Ambil Sendiri di Laundry').last,
          matching: find.byType(InkWell),
        )
        .last;
    await tester.ensureVisible(handoverOption);
    await tester.tap(handoverOption);
    await tester.pumpAndSettle();
    await tester.ensureVisible(receiptOption);
    await tester.tap(receiptOption);
    await tester.pumpAndSettle();

    expect(find.text('Nama penerima'), findsNothing);
    expect(find.text('Biaya dihitung setelah penimbangan'), findsOneWidget);
    expect(find.textContaining('Rp 7.000'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.ensureVisible(find.text('Buat Pesanan'));
    await tester.tap(find.text('Buat Pesanan'));
    await tester.pumpAndSettle();
    expect(find.text('Periksa pesanan Anda'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('admin confirms a customer order before accepting it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = await LaundryStorage.open();
    final data = await storage.load();
    data.orders.add(
      testOrder(
        id: 'LS-20261209-PENDING',
        customerId: 'PLG-001',
        customerName: 'Nadia Putri',
        total: 7000,
      ).copyWith(status: 'Menunggu Konfirmasi'),
    );
    await storage.save(data);

    await tester.pumpWidget(const LaundryApp());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'admin');
    await tester.enterText(find.byType(TextField).at(1), 'admin123');
    await tester.tap(find.byKey(const ValueKey('loginButton')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Pesanan & Pelanggan').last);
    await tester.pumpAndSettle();
    expect(find.text('Daftar Pesanan'), findsWidgets);
    expect(find.text('Menunggu Konfirmasi'), findsOneWidget);
    expect(find.text('Bayar'), findsNothing);

    await tester.tap(find.widgetWithText(FilledButton, 'Terima pesanan').first);
    await tester.pumpAndSettle();
    expect(find.text('Terima pesanan?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Terima pesanan').last);
    await tester.pumpAndSettle();

    final saved = await (await LaundryStorage.open()).load();
    expect(saved.orders.single.status, 'Pesanan Diterima');
    expect(
      find.widgetWithText(OutlinedButton, 'Simpan Hasil Penimbangan'),
      findsOneWidget,
    );

    await tester.tap(find.text('Riwayat').last);
    await tester.pumpAndSettle();
    expect(find.text('Riwayat transaksi'), findsOneWidget);
    expect(find.textContaining('LS-20261209-PENDING'), findsWidgets);
  });

  testWidgets('admin weighs laundry and calculates the customer price', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = await LaundryStorage.open();
    final data = await storage.load();
    data.orders.add(
      testOrder(
        id: 'LS-WEIGHT',
        customerId: 'PLG-001',
        customerName: 'Nadia Putri',
        total: 0,
      ).copyWith(
        quantity: 0,
        status: 'Menunggu Penimbangan',
        receiptMethod: 'Antar ke Rumah',
      ),
    );
    await storage.save(data);

    await tester.pumpWidget(const LaundryApp());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'admin');
    await tester.enterText(find.byType(TextField).at(1), 'admin123');
    await tester.tap(find.byKey(const ValueKey('loginButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pesanan & Pelanggan').last);
    await tester.pumpAndSettle();

    final weighButton = find.widgetWithText(
      OutlinedButton,
      'Simpan Hasil Penimbangan',
    );
    await tester.ensureVisible(weighButton);
    await tester.tap(weighButton);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), '2,5');
    await tester.enterText(find.byType(TextFormField).at(1), '5000');
    await tester.enterText(find.byType(TextFormField).at(2), '22500');
    await tester.tap(
      find.widgetWithText(FilledButton, 'Simpan Hasil Penimbangan'),
    );
    await tester.pumpAndSettle();

    final saved = await (await LaundryStorage.open()).load();
    final order = saved.orders.singleWhere((item) => item.id == 'LS-WEIGHT');
    expect(order.quantity, 2.5);
    expect(order.deliveryFee, 5000);
    expect(order.total, 22500);
    expect(order.status, 'Menunggu Pembayaran');
  });

  testWidgets('customer selects payment after weighing', (tester) async {
    final storage = await LaundryStorage.open();
    final data = await storage.load();
    data.orders.add(
      testOrder(
        id: 'LS-CONFIRM-COST',
        customerId: 'PLG-001',
        customerName: 'Nadia Putri',
        total: 14000,
      ).copyWith(quantity: 2, status: 'Menunggu Pembayaran'),
    );
    await storage.save(data);

    await tester.pumpWidget(const LaundryApp());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'pelanggan');
    await tester.enterText(find.byType(TextField).at(1), 'pelanggan123');
    await tester.tap(find.byKey(const ValueKey('loginButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pesanan Saya'));
    await tester.pumpAndSettle();

    final paymentButton = find.widgetWithText(ElevatedButton, 'Bayar');
    await tester.ensureVisible(paymentButton);
    await tester.tap(paymentButton);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Pilih bayar tunai'));
    await tester.pumpAndSettle();

    final saved = await (await LaundryStorage.open()).load();
    expect(saved.orders.single.paymentMethod, 'Tunai');
    expect(saved.orders.single.status, 'Menunggu Pembayaran');
  });

  testWidgets('orders tab lists all orders and history shows completed only', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = await LaundryStorage.open();
    final data = await storage.load();
    data.orders.addAll([
      testOrder(
        id: 'LS-20261209-ACTIVE',
        customerId: 'PLG-001',
        customerName: 'Nadia Putri',
        total: 7000,
      ),
      testOrder(
        id: 'LS-20261209-DONE',
        customerId: 'PLG-001',
        customerName: 'Nadia Putri',
        total: 9000,
      ).copyWith(status: 'Selesai', pickedAt: DateTime(2026, 12, 9, 16)),
    ]);
    await storage.save(data);

    await tester.pumpWidget(const LaundryApp());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'admin');
    await tester.enterText(find.byType(TextField).at(1), 'admin123');
    await tester.tap(find.byKey(const ValueKey('loginButton')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Pesanan & Pelanggan').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('LS-20261209-ACTIVE'), findsOneWidget);
    expect(find.textContaining('LS-20261209-DONE'), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<String>), findsNWidgets(3));

    await tester.tap(find.text('Riwayat').last);
    await tester.pumpAndSettle();
    expect(find.text('Riwayat transaksi'), findsOneWidget);
    expect(find.textContaining('LS-20261209-DONE'), findsOneWidget);
    expect(find.text('Selesai: 09/12/2026'), findsOneWidget);
    expect(find.textContaining('LS-20261209-ACTIVE'), findsNothing);
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
  });

  testWidgets('reports use paid dates and the selected chart period', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final storage = await LaundryStorage.open();
    final data = await storage.load();
    data.orders.addAll([
      testOrder(
        id: 'LS-REPORT-TODAY',
        customerId: 'PLG-REPORT',
        customerName: 'Pelanggan Laporan',
        total: 14000,
        paid: 5000,
      ).copyWith(
        payments: [
          LaundryPayment(
            amount: 5000,
            method: 'Tunai',
            paidAt: today.add(const Duration(hours: 10)),
          ),
        ],
      ),
      testOrder(
        id: 'LS-REPORT-YESTERDAY',
        customerId: 'PLG-REPORT',
        customerName: 'Pelanggan Laporan',
        total: 7000,
        paid: 2000,
      ).copyWith(
        payments: [
          LaundryPayment(
            amount: 2000,
            method: 'QRIS',
            paidAt: yesterday.add(const Duration(hours: 14)),
          ),
        ],
      ),
    ]);
    await storage.save(data);

    await tester.pumpWidget(const LaundryApp());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'admin');
    await tester.enterText(find.byType(TextField).at(1), 'admin123');
    await tester.tap(find.byKey(const ValueKey('loginButton')));
    await tester.pumpAndSettle();

    expect(find.text('Rp 5.000'), findsOneWidget);
    await tester.tap(find.text('Laporan').last);
    await tester.pumpAndSettle();
    expect(find.text('Grafik pendapatan harian'), findsOneWidget);
    expect(find.text('5rb'), findsOneWidget);

    await tester.tap(find.byTooltip('Tanggal sebelumnya'));
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(OutlinedButton, formatDate(yesterday)),
      findsOneWidget,
    );
    expect(find.text('2rb'), findsOneWidget);

    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mingguan').last);
    await tester.pumpAndSettle();
    expect(find.text('Grafik pendapatan mingguan'), findsOneWidget);
    expect(find.textContaining('Total Rp 7.000'), findsOneWidget);
  });

  testWidgets('admin can accept or reject orders in order management', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = await LaundryStorage.open();
    final data = await storage.load();
    data.orders.addAll([
      testOrder(
        id: 'LS-20261209-ACCEPT',
        customerId: 'PLG-001',
        customerName: 'Nadia Putri',
        total: 7000,
      ).copyWith(status: 'Menunggu Konfirmasi'),
      testOrder(
        id: 'LS-20261209-REJECT',
        customerId: 'PLG-001',
        customerName: 'Nadia Putri',
        total: 9000,
      ).copyWith(status: 'Menunggu Konfirmasi'),
    ]);
    await storage.save(data);

    await tester.pumpWidget(const LaundryApp());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'admin');
    await tester.enterText(find.byType(TextField).at(1), 'admin123');
    await tester.tap(find.byKey(const ValueKey('loginButton')));
    await tester.pumpAndSettle();

    expect(find.text('Total pesanan'), findsOneWidget);
    expect(find.text('2'), findsNothing);
    await tester.tap(find.text('Pesanan & Pelanggan').last);
    await tester.pumpAndSettle();
    expect(find.text('Terima pesanan'), findsNWidgets(2));
    expect(find.text('Tolak pesanan'), findsNWidgets(2));

    final rejectButton = find
        .widgetWithText(OutlinedButton, 'Tolak pesanan')
        .first;
    await tester.ensureVisible(rejectButton);
    await tester.tap(rejectButton);
    await tester.pumpAndSettle();
    expect(find.text('Tolak pesanan?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Tolak pesanan'));
    await tester.pumpAndSettle();

    final acceptButton = find
        .widgetWithText(FilledButton, 'Terima pesanan')
        .first;
    await tester.ensureVisible(acceptButton);
    await tester.tap(acceptButton);
    await tester.pumpAndSettle();
    expect(find.text('Terima pesanan?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Terima pesanan').last);
    await tester.pumpAndSettle();

    final saved = await (await LaundryStorage.open()).load();
    expect(saved.orders.map((order) => order.status).toSet(), {
      'Ditolak',
      'Pesanan Diterima',
    });
    await tester.tap(find.text('Dashboard').last);
    await tester.pumpAndSettle();
    expect(find.text('1'), findsNWidgets(2));
  });

  testWidgets('customer sees when an order is ready for pickup', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = await LaundryStorage.open();
    final data = await storage.load();
    final readyAt = DateTime(2026, 12, 9, 15, 20);
    data.orders.add(
      testOrder(
        id: 'LS-20261209-READY',
        customerId: 'PLG-001',
        customerName: 'Nadia Putri',
        total: 7000,
      ).copyWith(status: 'Selesai', readyAt: readyAt),
    );
    await storage.save(data);

    await tester.pumpWidget(const LaundryApp());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'pelanggan');
    await tester.enterText(find.byType(TextField).at(1), 'pelanggan123');
    await tester.tap(find.byKey(const ValueKey('loginButton')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Pesanan selesai'), findsOneWidget);
    expect(find.text('Selesai sejak 09/12/2026 15:20'), findsOneWidget);
    expect(find.text('Selesai'), findsWidgets);

    await tester.tap(find.text('Pesanan Saya'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Tanggal masuk: 08/12/2026'), findsOneWidget);
    expect(find.text('Estimasi selesai: 10/12/2026'), findsOneWidget);
    expect(find.text('Metode pembayaran: Tunai'), findsOneWidget);
    expect(find.text('Status pembayaran: Menunggu pembayaran'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Lihat Nota'), findsNothing);
    expect(find.text('Cetak Nota'), findsNothing);
    expect(find.text('Selesai'), findsWidgets);

    final saved = await (await LaundryStorage.open()).load();
    expect(saved.orders.single.status, 'Selesai');
  });

  testWidgets('customer can choose QRIS saved locally by admin', (
    tester,
  ) async {
    final storage = await LaundryStorage.open();
    final data = await storage.load();
    data.orders.add(
      testOrder(
        id: 'LS-QRIS',
        customerId: 'PLG-001',
        customerName: 'Nadia Putri',
        total: 7000,
      ).copyWith(status: 'Sedang Diproses'),
    );
    await storage.save(data);
    await storage.saveLocalQris(
      bytes: base64Decode('iVBORw0KGgo='),
      fileName: 'qris.png',
      contentType: 'image/png',
    );

    await tester.pumpWidget(const LaundryApp());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'pelanggan');
    await tester.enterText(find.byType(TextField).at(1), 'pelanggan123');
    await tester.tap(find.byKey(const ValueKey('loginButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pesanan Saya'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Bayar'));
    await tester.tap(find.text('Bayar'));
    await tester.pumpAndSettle();

    final paymentMethod = find.byType(DropdownButtonFormField<String>).last;
    await tester.ensureVisible(paymentMethod);
    await tester.pumpAndSettle();
    await tester.tap(paymentMethod);
    await tester.pumpAndSettle();
    expect(find.text('QRIS'), findsWidgets);
  });

  testWidgets(
    'QRIS remains visible but unavailable without a configured code',
    (tester) async {
      final storage = await LaundryStorage.open();
      final data = await storage.load();
      data.orders.add(
        testOrder(
          id: 'LS-NO-QRIS',
          customerId: 'PLG-001',
          customerName: 'Nadia Putri',
          total: 7000,
        ).copyWith(status: 'Sedang Diproses'),
      );
      await storage.save(data);
      await tester.pumpWidget(const LaundryApp());
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), 'pelanggan');
      await tester.enterText(find.byType(TextField).at(1), 'pelanggan123');
      await tester.tap(find.byKey(const ValueKey('loginButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pesanan Saya'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Bayar'));
      await tester.tap(find.text('Bayar'));
      await tester.pumpAndSettle();

      final paymentMethod = find.byType(DropdownButtonFormField<String>).last;
      await tester.ensureVisible(paymentMethod);
      await tester.tap(paymentMethod);
      await tester.pumpAndSettle();

      final qrisItem = tester.widget<DropdownMenuItem<String>>(
        find.widgetWithText(DropdownMenuItem<String>, 'QRIS'),
      );
      expect(qrisItem.enabled, isFalse);
      expect(find.text('QRIS resmi Bersih Laundry'), findsNothing);
    },
  );

  testWidgets('customer can choose on-site payment when QRIS is unconfigured', (
    tester,
  ) async {
    final storage = await LaundryStorage.open();
    final data = await storage.load();
    const customer = LaundryCustomer(
      id: 'PLG-001',
      name: 'Nadia Putri',
      phone: '081200000001',
      address: 'Jalan Uji',
    );
    data.customers.add(customer);
    data.orders.add(
      testOrder(
        id: 'LS-20261208-BAYAR',
        customerId: customer.id,
        customerName: customer.name,
        total: 7000,
      ).copyWith(paymentMethod: 'QRIS'),
    );
    await storage.save(data);

    await tester.pumpWidget(const LaundryApp());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'pelanggan');
    await tester.enterText(find.byType(TextField).at(1), 'pelanggan123');
    await tester.tap(find.byKey(const ValueKey('loginButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pesanan Saya'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Bayar'));
    await tester.tap(find.text('Bayar'));
    await tester.pumpAndSettle();

    expect(find.text('Pembayaran pesanan'), findsOneWidget);
    expect(find.text('Bayar di tempat'), findsOneWidget);
    final paymentMethod = find.byType(DropdownButtonFormField<String>).last;
    await tester.tap(paymentMethod);
    await tester.pumpAndSettle();
    final qrisItem = tester.widget<DropdownMenuItem<String>>(
      find.widgetWithText(DropdownMenuItem<String>, 'QRIS').last,
    );
    expect(qrisItem.enabled, isFalse);
    expect(find.text('QRIS resmi Bersih Laundry'), findsNothing);
    expect(find.text('Transfer'), findsNothing);

    await tester.tap(find.text('Tunai').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pilih bayar tunai'));
    await tester.pumpAndSettle();

    await (await SharedPreferences.getInstance()).reload();
    final saved = await (await LaundryStorage.open()).load();
    expect(saved.orders.single.paymentMethod, 'Tunai');
    expect(saved.orders.single.payments, isEmpty);
    expect(saved.orders.single.paymentStatus, 'Belum Dibayar');
  });

  testWidgets('admin can confirm a cash payment without QRIS verification', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = await LaundryStorage.open();
    final data = await storage.load();
    data.orders.add(
      testOrder(
        id: 'LS-CASH-CONFIRM',
        customerId: 'PLG-CASH',
        customerName: 'Pelanggan Tunai',
        total: 7000,
      ),
    );
    await storage.save(data);

    await tester.pumpWidget(const LaundryApp());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'admin');
    await tester.enterText(find.byType(TextField).at(1), 'admin123');
    await tester.tap(find.byKey(const ValueKey('loginButton')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Verifikasi pembayaran').last);
    await tester.pumpAndSettle();
    final confirmPayment = find.text('Tunai diterima').last;
    await tester.ensureVisible(confirmPayment);
    await tester.tap(confirmPayment);
    await tester.pumpAndSettle();
    expect(find.text('Konfirmasi pembayaran tunai'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Tunai diterima'));
    await tester.pumpAndSettle();

    final saved = await (await LaundryStorage.open()).load();
    expect(saved.orders.single.isPaid, isTrue);
    expect(saved.orders.single.paymentMethod, 'Tunai');
    expect(saved.orders.single.payments.single.status, 'Lunas');
  });

  testWidgets('admin approves a payment proof and marks order paid', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    final storage = await LaundryStorage.open();
    final data = await storage.load();
    data.customers.addAll(const [
      LaundryCustomer(
        id: 'PLG-001',
        name: 'Nadia Putri',
        phone: '081200000001',
        address: 'Alamat Nadia',
      ),
      LaundryCustomer(
        id: 'PLG-002',
        name: 'Bima Pratama',
        phone: '081200000002',
        address: 'Alamat Bima',
      ),
    ]);
    data.orders.addAll([
      testOrder(
        id: 'LS-20261208-TEST1',
        customerId: 'PLG-001',
        customerName: 'Nadia Putri',
        total: 14000,
      ),
      testOrder(
        id: 'LS-20261208-TEST2',
        customerId: 'PLG-002',
        customerName: 'Bima Pratama',
        total: 18000,
        paid: 5000,
      ),
    ]);
    final index = data.orders.indexWhere(
      (order) => order.customerId == 'PLG-001' && !order.isPaid,
    );
    final order = data.orders[index];
    final proof = LaundryPayment(
      amount: order.balance,
      method: 'QRIS',
      paidAt: DateTime(2026, 12, 8),
      status: 'Menunggu Verifikasi',
      proofBase64: 'R0lGODlhAQABAAD/ACwAAAAAAQABAAACADs=',
      proofName: 'bukti.gif',
    );
    data.orders[index] = order.copyWith(
      paymentMethod: 'QRIS',
      payments: [...order.payments, proof],
    );
    final rejectedIndex = data.orders.indexWhere(
      (item) => item.customerId == 'PLG-002' && !item.isPaid,
    );
    final rejectedOrder = data.orders[rejectedIndex];
    final rejectedProof = LaundryPayment(
      amount: rejectedOrder.balance,
      method: 'QRIS',
      paidAt: DateTime(2026, 12, 8),
      status: 'Menunggu Verifikasi',
      proofBase64: 'R0lGODlhAQABAAD/ACwAAAAAAQABAAACADs=',
      proofName: 'bukti-transfer.gif',
    );
    data.orders[rejectedIndex] = rejectedOrder.copyWith(
      paymentMethod: 'QRIS',
      payments: [...rejectedOrder.payments, rejectedProof],
    );
    await storage.save(data);

    await tester.pumpWidget(const LaundryApp());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'admin');
    await tester.enterText(find.byType(TextField).at(1), 'admin123');
    await tester.tap(find.byKey(const ValueKey('loginButton')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Verifikasi pembayaran'));
    await tester.pumpAndSettle();
    final approveProof = find.text('Setujui & lunaskan').first;
    await tester.ensureVisible(approveProof);
    await tester.tap(approveProof);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Tolak bukti'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      'Nominal pada bukti tidak sesuai.',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Tolak bukti'));
    await tester.pumpAndSettle();

    await (await SharedPreferences.getInstance()).reload();
    final reloaded = await (await LaundryStorage.open()).load();
    final approvedOrder = reloaded.orders.firstWhere(
      (item) => item.id == order.id,
    );
    expect(approvedOrder.isPaid, isTrue);
    expect(approvedOrder.paymentStatus, 'Pembayaran Berhasil');
    expect(approvedOrder.payments.last.status, 'Lunas');
    final rejectedSavedOrder = reloaded.orders.firstWhere(
      (item) => item.id == rejectedOrder.id,
    );
    expect(rejectedSavedOrder.paid, rejectedOrder.paid);
    expect(rejectedSavedOrder.paymentStatus, 'Pembayaran Ditolak');
    expect(rejectedSavedOrder.payments.last.rejectionReason, isNotEmpty);
  });

  test('saves orders and payment history across storage reloads', () async {
    final storage = await LaundryStorage.open();
    final data = await storage.load();
    expect(data.customers, isEmpty);
    expect(data.orders, isEmpty);
    expect(data.demoDataCleared, isTrue);
    expect(
      {for (final service in data.services) service.name: service.price},
      {
        'Cuci Kering': 7000,
        'Cuci Setrika': 10000,
        'Setrika Saja': 6000,
        'Express': 15000,
        'Kemeja': 8000,
        'Celana': 10000,
        'Jaket': 15000,
        'Selimut': 20000,
        'Sprei': 15000,
        'Bed Cover': 30000,
      },
    );
    const customer = LaundryCustomer(
      id: 'PLG-TEST',
      name: 'Pelanggan Uji',
      phone: '081200000001',
      address: 'Jalan Uji',
    );
    final order = testOrder(
      id: 'LS-20261208-TEST',
      customerId: customer.id,
      customerName: customer.name,
      total: 7000,
    );
    data.customers.add(customer);
    data.orders.add(order);
    final payment = LaundryPayment(
      amount: 1500,
      method: 'QRIS',
      paidAt: DateTime(2026, 12, 8),
      status: 'Menunggu Verifikasi',
      proofDownloadUrl: 'https://storage.example.test/proof',
      proofStoragePath: 'payment_proofs/LS-20261208-TEST/proof.png',
    );
    data.orders[0] = order.copyWith(
      paid: order.paid + payment.amount,
      paymentMethod: payment.method,
      payments: [...order.payments, payment],
    );
    await storage.save(data);
    await (await SharedPreferences.getInstance()).reload();

    final reloaded = await (await LaundryStorage.open()).load();
    expect(reloaded.orders.first.paid, order.paid + payment.amount);
    expect(reloaded.orders.first.payments.last.method, 'QRIS');
    expect(reloaded.orders.first.payments.last.amount, 1500);
    expect(
      reloaded.orders.first.payments.last.proofDownloadUrl,
      'https://storage.example.test/proof',
    );
    expect(
      reloaded.orders.first.payments.last.proofStoragePath,
      'payment_proofs/LS-20261208-TEST/proof.png',
    );
  });

  test('clears only legacy demo records and preserves customer data', () async {
    final storage = await LaundryStorage.open();
    final data = await storage.load();
    data.demoDataCleared = false;
    data.customers.addAll(const [
      LaundryCustomer(
        id: 'PLG-001',
        name: 'Nadia Putri',
        phone: '0812-3456-7890',
        address: 'Jl. Melati No. 12',
      ),
      LaundryCustomer(
        id: 'PLG-002',
        name: 'Bima Pratama',
        phone: '0813-7788-9900',
        address: 'Jl. Anggrek No. 8',
      ),
      LaundryCustomer(
        id: 'PLG-900',
        name: 'Pelanggan Baru',
        phone: '081200000009',
        address: 'Jl. Pengguna No. 9',
      ),
    ]);
    data.orders.addAll([
      testOrder(
        id: 'LS-20261208-101',
        customerId: 'PLG-001',
        customerName: 'Nadia Putri',
        total: 7000,
      ),
      testOrder(
        id: 'LS-PESANAN-PENGGUNA',
        customerId: 'PLG-001',
        customerName: 'Nadia Putri',
        total: 10000,
      ),
    ]);
    await storage.save(data);

    final migrated = await storage.load();

    expect(migrated.demoDataCleared, isTrue);
    expect(migrated.orders.map((order) => order.id), ['LS-PESANAN-PENGGUNA']);
    expect(migrated.customers.map((customer) => customer.id), [
      'PLG-001',
      'PLG-900',
    ]);
  });

  test('preserves legacy local QRIS images during migration', () async {
    final storage = await LaundryStorage.open();
    await storage.load();
    final preferences = await SharedPreferences.getInstance();
    final saved = jsonDecode(
      preferences.getString('laundry_management_data_v1')!,
    ) as Map<String, dynamic>;
    const legacyImage = 'iVBORw0KGgo=';
    saved['qrisImageBase64'] = legacyImage;
    await preferences.setString(
      'laundry_management_data_v1',
      jsonEncode(saved),
    );

    await storage.load();

    final migrated = jsonDecode(
      preferences.getString('laundry_management_data_v1')!,
    ) as Map<String, dynamic>;
    expect(migrated.containsKey('qrisImageBase64'), isFalse);
    final qris = await storage.loadLocalQris();
    expect(qris?.bytes, base64Decode(legacyImage));
    expect(qris?.fileName, 'qris.png');
    expect(qris?.contentType, 'image/png');
  });
}
