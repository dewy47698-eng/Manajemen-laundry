import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

import 'laundry_models.dart';

class LocalQrisImage {
  const LocalQrisImage({
    required this.bytes,
    required this.fileName,
    required this.contentType,
  });

  final Uint8List bytes;
  final String fileName;
  final String contentType;
}

class LaundryData {
  LaundryData({
    required this.customers,
    required this.services,
    required this.orders,
    required this.businessName,
    required this.businessAddress,
    required this.businessPhone,
    this.bankName = '',
    this.bankAccount = '',
    this.bankAccountName = '',
    this.demoDataCleared = false,
  });

  final List<LaundryCustomer> customers;
  final List<LaundryService> services;
  final List<LaundryOrder> orders;
  String businessName;
  String businessAddress;
  String businessPhone;
  String bankName;
  String bankAccount;
  String bankAccountName;
  bool demoDataCleared;
}

class LaundryStorage {
  static const _dataKey = 'laundry_management_data_v1';
  static const _localQrisKey = 'laundry_management_local_qris_v1';
  final SharedPreferences _preferences;

  LaundryStorage._(this._preferences);

  static Future<LaundryStorage> open() async =>
      LaundryStorage._(await SharedPreferences.getInstance());

  Future<LaundryData> load() async {
    final raw = _preferences.getString(_dataKey);
    if (raw == null) {
      final data = _sampleData();
      await save(data);
      return data;
    }

    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final data = LaundryData(
      customers: (decoded['customers'] as List<dynamic>)
          .map((item) => LaundryCustomer.fromJson(item as Map<String, dynamic>))
          .toList(),
      services: (decoded['services'] as List<dynamic>)
          .map((item) => LaundryService.fromJson(item as Map<String, dynamic>))
          .toList(),
      orders: (decoded['orders'] as List<dynamic>)
          .map((item) => LaundryOrder.fromJson(item as Map<String, dynamic>))
          .toList(),
      businessName: decoded['businessName'] as String,
      businessAddress: decoded['businessAddress'] as String,
      businessPhone: decoded['businessPhone'] as String,
      bankName: decoded['bankName'] as String? ?? '',
      bankAccount: decoded['bankAccount'] as String? ?? '',
      bankAccountName: decoded['bankAccountName'] as String? ?? '',
      demoDataCleared: decoded['demoDataCleared'] as bool? ?? false,
    );
    final servicesMigrated = _migrateServices(data);
    final ordersMigrated = _migrateOrders(data);
    if (servicesMigrated ||
        ordersMigrated ||
        decoded.containsKey('qrisImageBase64')) {
      if (decoded.containsKey('qrisImageBase64') &&
          _preferences.getString(_localQrisKey) == null) {
        await _migrateLegacyQris(decoded['qrisImageBase64']);
      }
      await save(data);
    }
    return data;
  }

  Future<void> _migrateLegacyQris(Object? legacyImage) async {
    if (legacyImage is! String || legacyImage.isEmpty) {
      throw const FormatException('Data QRIS lokal lama tidak valid.');
    }

    final bytes = Uint8List.fromList(base64Decode(legacyImage));
    final contentType = _legacyImageContentType(bytes);
    if (contentType == null) {
      throw const FormatException(
        'Format QRIS lokal lama bukan gambar JPG atau PNG.',
      );
    }

    await saveLocalQris(
      bytes: bytes,
      fileName: contentType == 'image/png' ? 'qris.png' : 'qris.jpg',
      contentType: contentType,
    );
  }

  String? _legacyImageContentType(Uint8List bytes) {
    const pngSignature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
    if (bytes.length >= pngSignature.length) {
      var isPng = true;
      for (var index = 0; index < pngSignature.length; index++) {
        if (bytes[index] != pngSignature[index]) {
          isPng = false;
          break;
        }
      }
      if (isPng) return 'image/png';
    }

    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'image/jpeg';
    }
    return null;
  }

  Future<void> save(LaundryData data) async {
    final saved = await _preferences.setString(
      _dataKey,
      jsonEncode({
        'customers': data.customers.map((item) => item.toJson()).toList(),
        'services': data.services.map((item) => item.toJson()).toList(),
        'orders': data.orders.map((item) => item.toJson()).toList(),
        'businessName': data.businessName,
        'businessAddress': data.businessAddress,
        'businessPhone': data.businessPhone,
        'bankName': data.bankName,
        'bankAccount': data.bankAccount,
        'bankAccountName': data.bankAccountName,
        'demoDataCleared': data.demoDataCleared,
      }),
    );
    if (!saved) {
      throw StateError('Data tidak dapat disimpan ke penyimpanan perangkat.');
    }
  }

  Future<LocalQrisImage?> loadLocalQris() async {
    final raw = _preferences.getString(_localQrisKey);
    if (raw == null) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic> ||
        decoded['imageBase64'] is! String ||
        decoded['fileName'] is! String ||
        decoded['contentType'] is! String) {
      throw const FormatException('Data QRIS lokal tidak valid.');
    }
    final fileName = decoded['fileName'] as String;
    final contentType = decoded['contentType'] as String;
    if (fileName.isEmpty ||
        (contentType != 'image/jpeg' && contentType != 'image/png')) {
      throw const FormatException('Metadata QRIS lokal tidak valid.');
    }
    return LocalQrisImage(
      bytes: Uint8List.fromList(base64Decode(decoded['imageBase64'] as String)),
      fileName: fileName,
      contentType: contentType,
    );
  }

  Future<void> saveLocalQris({
    required Uint8List bytes,
    required String fileName,
    required String contentType,
  }) async {
    final saved = await _preferences.setString(
      _localQrisKey,
      jsonEncode({
        'imageBase64': base64Encode(bytes),
        'fileName': fileName,
        'contentType': contentType,
      }),
    );
    if (!saved) {
      throw StateError('QRIS tidak dapat disimpan di perangkat ini.');
    }
  }

  Future<void> deleteLocalQris() async {
    await _preferences.remove(_localQrisKey);
  }

  LaundryData _sampleData() {
    return LaundryData(
      customers: [],
      services: _defaultServices(),
      orders: [],
      businessName: 'Bersih Laundry',
      businessAddress: 'Jl. Sudirman No. 24, Jakarta',
      businessPhone: '021-555-0188',
      demoDataCleared: true,
    );
  }

  bool _migrateServices(LaundryData data) {
    var changed = false;
    if (!data.demoDataCleared) {
      data.orders.removeWhere(
        (order) => RegExp(r'^LS-\d{8}-10[1-6]$').hasMatch(order.id),
      );
      const sampleCustomers = {
        'PLG-001': ('Nadia Putri', '0812-3456-7890', 'Jl. Melati No. 12'),
        'PLG-002': ('Bima Pratama', '0813-7788-9900', 'Jl. Anggrek No. 8'),
        'PLG-003': ('Siti Rahma', '0857-1200-4512', 'Jl. Kenanga No. 21'),
        'PLG-004': ('Andi Wijaya', '0821-5566-0033', 'Jl. Mawar No. 5'),
      };
      data.customers.removeWhere((customer) {
        final sample = sampleCustomers[customer.id];
        return sample != null &&
            sample.$1 == customer.name &&
            sample.$2 == customer.phone &&
            sample.$3 == customer.address &&
            !data.orders.any((order) => order.customerId == customer.id);
      });
      data.demoDataCleared = true;
      changed = true;
    }

    for (final service in _defaultServices()) {
      final index = data.services.indexWhere((item) => item.id == service.id);
      if (index < 0) {
        data.services.add(service);
        changed = true;
        continue;
      }

      final current = data.services[index];
      final isUnmodifiedLegacy =
          (service.id == 'SRV-004' &&
              current.name == 'Laundry Express' &&
              current.price == 15000) ||
          (service.id == 'SRV-005' &&
              current.name == 'Cuci Bed Cover' &&
              current.price == 25000) ||
          (service.id == 'SRV-006' &&
              current.name == 'Cuci Selimut' &&
              current.price == 20000);
      if (isUnmodifiedLegacy) {
        data.services[index] = service;
        changed = true;
      }
    }
    return changed;
  }

  bool _migrateOrders(LaundryData data) {
    var changed = false;
    for (var index = 0; index < data.orders.length; index++) {
      final order = data.orders[index];
      final migratedStatus = normalizeLaundryOrderStatus(order.status);
      if (migratedStatus != order.status) {
        data.orders[index] = order.copyWith(status: migratedStatus);
        changed = true;
      }
    }
    return changed;
  }

  List<LaundryService> _defaultServices() => [
    const LaundryService(
      id: 'SRV-001',
      name: 'Cuci Kering',
      unit: 'kg',
      price: 7000,
      duration: '2 hari',
      description: 'Cuci dan keringkan pakaian sehari-hari.',
    ),
    const LaundryService(
      id: 'SRV-002',
      name: 'Cuci Setrika',
      unit: 'kg',
      price: 10000,
      duration: '2 hari',
      description: 'Pakaian bersih, kering, dan rapi disetrika.',
    ),
    const LaundryService(
      id: 'SRV-003',
      name: 'Setrika Saja',
      unit: 'kg',
      price: 6000,
      duration: '1 hari',
      description: 'Setrika pakaian yang sudah dicuci.',
    ),
    const LaundryService(
      id: 'SRV-004',
      name: 'Express',
      unit: 'kg',
      price: 15000,
      duration: '6 jam',
      description: 'Layanan prioritas selesai dalam enam jam.',
    ),
    const LaundryService(
      id: 'SRV-005',
      name: 'Bed Cover',
      unit: 'item',
      price: 30000,
      duration: '3 hari',
      description: 'Perawatan bed cover ukuran single hingga queen.',
    ),
    const LaundryService(
      id: 'SRV-006',
      name: 'Selimut',
      unit: 'item',
      price: 20000,
      duration: '3 hari',
      description: 'Cuci bersih selimut berbagai ukuran.',
    ),
    const LaundryService(
      id: 'SRV-007',
      name: 'Kemeja',
      unit: 'item',
      price: 8000,
      duration: '2 hari',
      description: 'Cuci dan setrika kemeja per potong.',
    ),
    const LaundryService(
      id: 'SRV-008',
      name: 'Celana',
      unit: 'item',
      price: 10000,
      duration: '2 hari',
      description: 'Cuci dan setrika celana per potong.',
    ),
    const LaundryService(
      id: 'SRV-009',
      name: 'Jaket',
      unit: 'item',
      price: 15000,
      duration: '3 hari',
      description: 'Perawatan jaket per potong.',
    ),
    const LaundryService(
      id: 'SRV-010',
      name: 'Sprei',
      unit: 'item',
      price: 15000,
      duration: '3 hari',
      description: 'Cuci sprei per set.',
    ),
  ];
}
