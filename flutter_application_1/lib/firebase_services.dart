import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';

import 'laundry_models.dart';
import 'laundry_storage.dart';

class FirebaseUserRole {
  const FirebaseUserRole({
    required this.role,
    this.customerId,
    this.displayName,
  });

  final String role;
  final String? customerId;
  final String? displayName;
}

class QrisImage {
  const QrisImage({
    required this.downloadUrl,
    required this.storagePath,
    required this.fileName,
    required this.contentType,
  });

  final String downloadUrl;
  final String storagePath;
  final String fileName;
  final String contentType;

  factory QrisImage.fromFirestore(Map<String, dynamic> data) {
    final downloadUrl = data['downloadUrl'];
    final storagePath = data['storagePath'];
    final fileName = data['fileName'];
    final contentType = data['contentType'];
    if (downloadUrl is! String ||
        storagePath is! String ||
        fileName is! String ||
        contentType is! String ||
        downloadUrl.isEmpty ||
        storagePath.isEmpty ||
        fileName.isEmpty) {
      throw const FormatException('Metadata QRIS Firestore tidak valid.');
    }
    return QrisImage(
      downloadUrl: downloadUrl,
      storagePath: storagePath,
      fileName: fileName,
      contentType: contentType,
    );
  }
}

class FirebaseServices {
  FirebaseServices({
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
    FirebaseStorage? storage,
    FirebaseFunctions? functions,
  }) : auth = auth ?? FirebaseAuth.instance,
       firestore = firestore ?? FirebaseFirestore.instance,
       storage = storage ?? FirebaseStorage.instance,
       functions = functions ?? FirebaseFunctions.instance;

  final FirebaseAuth auth;
  final FirebaseFirestore firestore;
  final FirebaseStorage storage;
  final FirebaseFunctions functions;

  Future<String> createQrisCheckout(String orderId) async {
    final result = await functions
        .httpsCallable('createQrisCheckout')
        .call<Map<String, dynamic>>({'orderId': orderId});
    final checkoutUrl = result.data['checkoutUrl'];
    if (checkoutUrl is! String || checkoutUrl.isEmpty) {
      throw StateError('Midtrans tidak mengembalikan URL checkout.');
    }
    return checkoutUrl;
  }

  Future<void> confirmCashPayment(String orderId) async {
    await functions
        .httpsCallable('confirmCashPayment')
        .call<Map<String, dynamic>>({'orderId': orderId});
  }

  Future<FirebaseUserRole?> getUserRole(String uid) async {
    final snapshot = await firestore.collection('users').doc(uid).get();
    final data = snapshot.data();
    if (!snapshot.exists || data == null || data['role'] is! String) {
      return null;
    }
    return FirebaseUserRole(
      role: (data['role'] as String).toLowerCase(),
      customerId: data['customerId'] as String?,
      displayName: data['name'] as String?,
    );
  }

  Future<QrisImage?> getQrisImage() async {
    final snapshot = await firestore.collection('settings').doc('qris').get();
    final data = snapshot.data();
    if (!snapshot.exists || data == null) return null;
    return QrisImage.fromFirestore(data);
  }

  Future<QrisImage> saveQrisImage({
    required Uint8List bytes,
    required String fileName,
    required String extension,
  }) async {
    final userId = auth.currentUser?.uid;
    if (userId == null) {
      throw StateError('Admin harus login dengan Firebase Authentication.');
    }
    final normalizedExtension = extension.toLowerCase();
    final contentType = switch (normalizedExtension) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      _ => throw ArgumentError.value(
        extension,
        'extension',
        'Format tidak didukung.',
      ),
    };
    final document = firestore.collection('settings').doc('qris');
    final storagePath =
        'qris/${DateTime.now().microsecondsSinceEpoch}.$normalizedExtension';
    final object = storage.ref(storagePath);
    await object.putData(bytes, SettableMetadata(contentType: contentType));
    final downloadUrl = await object.getDownloadURL();
    final image = QrisImage(
      downloadUrl: downloadUrl,
      storagePath: storagePath,
      fileName: fileName,
      contentType: contentType,
    );

    await document.set({
      'downloadUrl': image.downloadUrl,
      'storagePath': image.storagePath,
      'fileName': image.fileName,
      'contentType': image.contentType,
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': userId,
    });

    return image;
  }

  Future<bool> deleteQrisImage() async {
    final document = firestore.collection('settings').doc('qris');
    final previous = await getQrisImage();
    if (previous == null) return true;
    await document.delete();
    try {
      await storage.ref(previous.storagePath).delete();
      return true;
    } on FirebaseException {
      return false;
    }
  }

  Stream<int> watchLaundryRevision() => firestore
      .collection('settings')
      .doc('dataSync')
      .snapshots()
      .map((snapshot) => snapshot.data()?['revision'] as int? ?? 0)
      .distinct();

  Future<LaundryData> loadOrMigrateLaundryData({
    required LaundryData localData,
    required String role,
    required String? customerId,
  }) async {
    if (role.toLowerCase() == 'admin') {
      final marker = firestore.collection('settings').doc('dataSync');
      final snapshot = await marker.get();
      if (snapshot.data()?['migrationVersion'] != 1) {
        await _migrateLocalData(localData);
        await firestore.runTransaction((transaction) async {
          final current = await transaction.get(marker);
          final revision = current.data()?['revision'];
          transaction.set(marker, {
            'migrationVersion': 1,
            'revision': (revision is int ? revision : 0) + 1,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        });
      }
    }
    return loadLaundryData(role: role, customerId: customerId);
  }

  Future<LaundryData> loadLaundryData({
    required String role,
    required String? customerId,
  }) async {
    final isAdmin = role.toLowerCase() == 'admin';
    if (!isAdmin && customerId == null) {
      throw StateError('ID pelanggan Firebase tidak tersedia.');
    }

    final customers = isAdmin
        ? await firestore.collection('customers').get()
        : null;
    final services = await firestore.collection('services').get();
    final orders = isAdmin
        ? await firestore.collection('orders').get()
        : await firestore
              .collection('orders')
              .where('customerId', isEqualTo: customerId)
              .get();
    final customer = isAdmin
        ? null
        : await firestore.collection('customers').doc(customerId).get();
    final business = await firestore
        .collection('settings')
        .doc('business')
        .get();
    final syncSettings = await firestore
        .collection('settings')
        .doc('dataSync')
        .get();

    return LaundryData(
      customers: isAdmin
          ? customers!.docs.map(_customerFromDocument).toList()
          : customer!.exists
          ? [_customerFromDocument(customer)]
          : <LaundryCustomer>[],
      services: services.docs
          .map((document) => LaundryService.fromJson(_documentData(document)))
          .toList(),
      orders: orders.docs
          .map((document) => LaundryOrder.fromJson(_documentData(document)))
          .toList(),
      businessName:
          business.data()?['businessName'] as String? ?? 'Bersih Laundry',
      businessAddress: business.data()?['businessAddress'] as String? ?? '',
      businessPhone: business.data()?['businessPhone'] as String? ?? '',
      bankName: business.data()?['bankName'] as String? ?? '',
      bankAccount: business.data()?['bankAccount'] as String? ?? '',
      bankAccountName: business.data()?['bankAccountName'] as String? ?? '',
      demoDataCleared: syncSettings.data()?['demoDataCleared'] as bool? ?? true,
    );
  }

  Future<void> syncLaundryData({
    required LaundryData data,
    required LaundryData previousData,
    required String role,
    required String? customerId,
  }) async {
    if (role.toLowerCase() == 'admin') {
      await _syncAdminData(data, previousData);
    } else {
      await _syncCustomerData(data, customerId);
    }
    await _bumpRevision(data.demoDataCleared);
  }

  Future<void> _migrateLocalData(LaundryData data) async {
    final customerCollection = firestore.collection('customers');
    final serviceCollection = firestore.collection('services');
    final orderCollection = firestore.collection('orders');
    final snapshots = await Future.wait([
      customerCollection.get(),
      serviceCollection.get(),
      orderCollection.get(),
    ]);
    final existingCustomerIds = snapshots[0].docs
        .map((item) => item.id)
        .toSet();
    final existingServiceIds = snapshots[1].docs.map((item) => item.id).toSet();
    final existingOrderIds = snapshots[2].docs.map((item) => item.id).toSet();

    for (final customer in data.customers) {
      if (!existingCustomerIds.contains(customer.id)) {
        await customerCollection.doc(customer.id).set(customer.toJson());
      }
    }
    for (final service in data.services) {
      if (!existingServiceIds.contains(service.id)) {
        await serviceCollection.doc(service.id).set(service.toJson());
      }
    }
    for (var index = 0; index < data.orders.length; index++) {
      var order = data.orders[index];
      if (existingOrderIds.contains(order.id)) continue;
      final reference = orderCollection.doc(order.id);
      await reference.set(_orderToFirestore(order));
      order = await _uploadPaymentProofs(order);
      data.orders[index] = order;
      await reference.set(_orderToFirestore(order));
    }

    final business = firestore.collection('settings').doc('business');
    if (!(await business.get()).exists) {
      await business.set(_businessToFirestore(data));
    }
  }

  Future<void> _syncAdminData(
    LaundryData data,
    LaundryData previousData,
  ) async {
    final customers = firestore.collection('customers');
    final services = firestore.collection('services');
    final orders = firestore.collection('orders');
    final snapshots = await Future.wait([
      customers.get(),
      services.get(),
      orders.get(),
    ]);
    final writes = <void Function(WriteBatch)>[];
    final remoteCustomers = {
      for (final item in snapshots[0].docs) item.id: item.data(),
    };
    final remoteServices = {
      for (final item in snapshots[1].docs) item.id: item.data(),
    };
    final remoteOrders = {
      for (final item in snapshots[2].docs) item.id: item.data(),
    };
    final oldCustomers = {
      for (final item in previousData.customers) item.id: item,
    };
    final oldServices = {
      for (final item in previousData.services) item.id: item,
    };
    final oldOrders = {for (final item in previousData.orders) item.id: item};
    final newCustomers = {for (final item in data.customers) item.id: item};
    final newServices = {for (final item in data.services) item.id: item};
    final newOrders = {for (final item in data.orders) item.id: item};

    for (final customer in data.customers) {
      final previous = oldCustomers[customer.id];
      final current = remoteCustomers[customer.id];
      if (previous != null && _sameJson(previous.toJson(), customer.toJson())) {
        continue;
      }
      if (previous != null &&
          (current == null || !_sameJson(current, previous.toJson()))) {
        throw StateError(
          'Data pelanggan ${customer.id} berubah di Firebase. '
          'Muat ulang sebelum menyimpan.',
        );
      }
      if (previous == null && current != null) {
        throw StateError(
          'ID pelanggan ${customer.id} sudah digunakan di Firebase.',
        );
      }
      writes.add(
        (batch) => batch.set(customers.doc(customer.id), customer.toJson()),
      );
    }

    for (final service in data.services) {
      final previous = oldServices[service.id];
      final current = remoteServices[service.id];
      if (previous != null && _sameJson(previous.toJson(), service.toJson())) {
        continue;
      }
      if (previous != null &&
          (current == null || !_sameJson(current, previous.toJson()))) {
        throw StateError(
          'Layanan ${service.name} berubah di Firebase. Muat ulang sebelum '
          'menyimpan.',
        );
      }
      if (previous == null && current != null) {
        throw StateError(
          'ID layanan ${service.id} sudah digunakan di Firebase.',
        );
      }
      writes.add(
        (batch) => batch.set(services.doc(service.id), service.toJson()),
      );
    }

    for (var index = 0; index < data.orders.length; index++) {
      var order = data.orders[index];
      final previous = oldOrders[order.id];
      final current = remoteOrders[order.id];
      order = await _uploadPaymentProofs(order);
      data.orders[index] = order;
      if (previous != null &&
          _sameJson(_orderToFirestore(previous), _orderToFirestore(order))) {
        continue;
      }
      if (previous != null &&
          (current == null ||
              !_sameJson(current, _orderToFirestore(previous)))) {
        throw StateError(
          'Pesanan ${order.id} berubah di Firebase. Muat ulang sebelum '
          'menyimpan.',
        );
      }
      if (previous == null && current != null) {
        throw StateError(
          'Nomor pesanan ${order.id} sudah digunakan di Firebase.',
        );
      }
      writes.add(
        (batch) => batch.set(orders.doc(order.id), _orderToFirestore(order)),
      );
    }

    for (final previous in previousData.customers) {
      if (newCustomers.containsKey(previous.id)) continue;
      final current = remoteCustomers[previous.id];
      if (current != null) {
        if (!_sameJson(current, previous.toJson())) {
          throw StateError(
            'Data pelanggan ${previous.id} berubah di Firebase dan tidak '
            'dapat dihapus sekarang.',
          );
        }
        if (snapshots[2].docs.any(
          (document) => document.data()['customerId'] == previous.id,
        )) {
          throw StateError(
            'Pelanggan ${previous.name} masih memiliki pesanan di Firebase.',
          );
        }
        writes.add((batch) => batch.delete(customers.doc(previous.id)));
      }
    }
    for (final previous in previousData.services) {
      if (newServices.containsKey(previous.id)) continue;
      final current = remoteServices[previous.id];
      if (current != null) {
        if (!_sameJson(current, previous.toJson())) {
          throw StateError(
            'Layanan ${previous.name} berubah di Firebase dan tidak dapat '
            'dihapus sekarang.',
          );
        }
        writes.add((batch) => batch.delete(services.doc(previous.id)));
      }
    }
    for (final previous in previousData.orders) {
      if (newOrders.containsKey(previous.id)) continue;
      final current = remoteOrders[previous.id];
      if (current != null) {
        if (!_sameJson(current, _orderToFirestore(previous))) {
          throw StateError(
            'Pesanan ${previous.id} berubah di Firebase dan tidak dapat '
            'dihapus sekarang.',
          );
        }
        writes.add((batch) => batch.delete(orders.doc(previous.id)));
      }
    }

    final previousBusiness = _businessToFirestore(previousData);
    final currentBusiness = await firestore
        .collection('settings')
        .doc('business')
        .get();
    if (!_sameJson(previousBusiness, _businessToFirestore(data))) {
      if (currentBusiness.exists &&
          !_sameJson(currentBusiness.data(), previousBusiness)) {
        throw StateError(
          'Profil usaha berubah di Firebase. Muat ulang sebelum menyimpan.',
        );
      }
      writes.add(
        (batch) => batch.set(
          firestore.collection('settings').doc('business'),
          _businessToFirestore(data),
        ),
      );
    }
    for (var start = 0; start < writes.length; start += 450) {
      final batch = firestore.batch();
      for (final write in writes.skip(start).take(450)) {
        write(batch);
      }
      await batch.commit();
    }
  }

  Future<void> _syncCustomerData(LaundryData data, String? customerId) async {
    if (customerId == null) {
      throw StateError('ID pelanggan Firebase tidak tersedia.');
    }
    final customer = data.customers.where((item) => item.id == customerId);
    if (customer.isNotEmpty) {
      await firestore
          .collection('customers')
          .doc(customerId)
          .set(customer.first.toJson(), SetOptions(merge: true));
    }
    for (var index = 0; index < data.orders.length; index++) {
      var order = data.orders[index];
      if (order.customerId != customerId) continue;
      final reference = firestore.collection('orders').doc(order.id);
      final current = await reference.get();
      if (!current.exists) {
        final initialData = _orderToFirestore(order);
        await reference.set(initialData);
        order = await _uploadPaymentProofs(order);
        data.orders[index] = order;
        final nextData = _orderToFirestore(order);
        if (!_sameJson(initialData, nextData)) {
          await reference.set(nextData, SetOptions(merge: true));
        }
        continue;
      }

      order = await _uploadPaymentProofs(order);
      data.orders[index] = order;
      final nextData = _orderToFirestore(order);
      final currentData = current.data()!;
      final changes = <String, Object?>{};
      for (final field in ['status', 'paymentMethod', 'payments']) {
        if (jsonEncode(currentData[field]) != jsonEncode(nextData[field])) {
          changes[field] = nextData[field];
        }
      }
      if (currentData['status'] != nextData['status'] &&
          currentData['status'] == 'Siap diambil' &&
          nextData['status'] == 'Pesanan diterima pelanggan') {
        changes['status'] = 'Pesanan diterima pelanggan';
        changes['pickedAt'] = nextData['pickedAt'];
      }
      if (changes.isNotEmpty) await reference.update(changes);
    }
  }

  Future<LaundryOrder> _uploadPaymentProofs(LaundryOrder order) async {
    var changed = false;
    final payments = <LaundryPayment>[];
    for (final payment in order.payments) {
      if (payment.proofBase64 == null ||
          payment.proofStoragePath != null ||
          payment.method != 'QRIS') {
        payments.add(payment);
        continue;
      }
      final extension = (payment.proofName ?? '').split('.').last.toLowerCase();
      final contentType = switch (extension) {
        'jpg' || 'jpeg' => 'image/jpeg',
        'png' => 'image/png',
        _ => throw FormatException(
          'Format bukti pembayaran ${payment.proofName ?? ''} tidak didukung.',
        ),
      };
      final path =
          'payment_proofs/${order.id}/${DateTime.now().microsecondsSinceEpoch}_'
          '${payments.length}.$extension';
      final object = storage.ref(path);
      await object.putData(
        base64Decode(payment.proofBase64!),
        SettableMetadata(contentType: contentType),
      );
      final downloadUrl = await object.getDownloadURL();
      payments.add(
        LaundryPayment(
          amount: payment.amount,
          method: payment.method,
          paidAt: payment.paidAt,
          status: payment.status,
          proofBase64: payment.proofBase64,
          proofName: payment.proofName,
          proofDownloadUrl: downloadUrl,
          proofStoragePath: path,
          rejectionReason: payment.rejectionReason,
          providerOrderId: payment.providerOrderId,
          transactionId: payment.transactionId,
          checkoutUrl: payment.checkoutUrl,
        ),
      );
      changed = true;
    }
    return changed ? order.copyWith(payments: payments) : order;
  }

  Future<void> _bumpRevision(bool demoDataCleared) async {
    final reference = firestore.collection('settings').doc('dataSync');
    await firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(reference);
      final current = snapshot.data()?['revision'];
      final values = <String, Object?>{
        'revision': (current is int ? current : 0) + 1,
        'demoDataCleared': demoDataCleared,
        'updatedAt': FieldValue.serverTimestamp(),
      };
      final migrationVersion = snapshot.data()?['migrationVersion'];
      if (migrationVersion != null) {
        values['migrationVersion'] = migrationVersion;
      }
      transaction.set(reference, values, SetOptions(merge: true));
    });
  }

  Map<String, dynamic> _documentData(
    QueryDocumentSnapshot<Map<String, dynamic>> document,
  ) => {...document.data(), 'id': document.data()['id'] ?? document.id};

  LaundryCustomer _customerFromDocument(
    DocumentSnapshot<Map<String, dynamic>> document,
  ) => LaundryCustomer.fromJson({
    ...document.data()!,
    'id': document.data()!['id'] ?? document.id,
  });

  Map<String, Object?> _orderToFirestore(LaundryOrder order) {
    final data = order.toJson();
    data['payments'] = order.payments.map((payment) {
      final value = payment.toJson();
      value['proofBase64'] = null;
      return value;
    }).toList();
    return data;
  }

  Map<String, Object?> _businessToFirestore(LaundryData data) => {
    'businessName': data.businessName,
    'businessAddress': data.businessAddress,
    'businessPhone': data.businessPhone,
    'bankName': data.bankName,
    'bankAccount': data.bankAccount,
    'bankAccountName': data.bankAccountName,
  };

  bool _sameJson(Object? first, Object? second) =>
      jsonEncode(_canonicalize(first)) == jsonEncode(_canonicalize(second));

  Object? _canonicalize(Object? value) {
    if (value is Map<String, dynamic>) {
      final keys = value.keys.toList()..sort();
      return {for (final key in keys) key: _canonicalize(value[key])};
    }
    if (value is List) return value.map(_canonicalize).toList();
    return value;
  }
}
