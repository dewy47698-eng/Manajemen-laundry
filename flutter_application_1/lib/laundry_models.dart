class LaundryCustomer {
  const LaundryCustomer({
    required this.id,
    required this.name,
    required this.phone,
    required this.address,
  });

  final String id;
  final String name;
  final String phone;
  final String address;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'phone': phone,
    'address': address,
  };

  factory LaundryCustomer.fromJson(Map<String, dynamic> json) =>
      LaundryCustomer(
        id: json['id'] as String,
        name: json['name'] as String,
        phone: json['phone'] as String,
        address: json['address'] as String? ?? '',
      );
}

class LaundryService {
  const LaundryService({
    required this.id,
    required this.name,
    required this.unit,
    required this.price,
    required this.duration,
    required this.description,
  });

  final String id;
  final String name;
  final String unit;
  final int price;
  final String duration;
  final String description;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'unit': unit,
    'price': price,
    'duration': duration,
    'description': description,
  };

  factory LaundryService.fromJson(Map<String, dynamic> json) => LaundryService(
    id: json['id'] as String,
    name: json['name'] as String,
    unit: json['unit'] as String,
    price: json['price'] as int,
    duration: json['duration'] as String,
    description: json['description'] as String? ?? '',
  );
}

class LaundryPayment {
  const LaundryPayment({
    required this.amount,
    required this.method,
    required this.paidAt,
    this.status = 'Lunas',
    this.proofBase64,
    this.proofName,
    this.proofDownloadUrl,
    this.proofStoragePath,
    this.rejectionReason,
    this.providerOrderId,
    this.transactionId,
    this.checkoutUrl,
  });

  final int amount;
  final String method;
  final DateTime paidAt;
  final String status;
  final String? proofBase64;
  final String? proofName;
  final String? proofDownloadUrl;
  final String? proofStoragePath;
  final String? rejectionReason;
  final String? providerOrderId;
  final String? transactionId;
  final String? checkoutUrl;

  Map<String, Object?> toJson() => {
    'amount': amount,
    'method': method,
    'paidAt': paidAt.toIso8601String(),
    'status': status,
    'proofBase64': proofBase64,
    'proofName': proofName,
    'proofDownloadUrl': proofDownloadUrl,
    'proofStoragePath': proofStoragePath,
    'rejectionReason': rejectionReason,
    'providerOrderId': providerOrderId,
    'transactionId': transactionId,
    'checkoutUrl': checkoutUrl,
  };

  factory LaundryPayment.fromJson(Map<String, dynamic> json) => LaundryPayment(
    amount: json['amount'] as int,
    method: json['method'] as String,
    paidAt: DateTime.parse(json['paidAt'] as String),
    status: json['status'] as String? ?? 'Lunas',
    proofBase64: json['proofBase64'] as String?,
    proofName: json['proofName'] as String?,
    proofDownloadUrl: json['proofDownloadUrl'] as String?,
    proofStoragePath: json['proofStoragePath'] as String?,
    rejectionReason: json['rejectionReason'] as String?,
    providerOrderId: json['providerOrderId'] as String?,
    transactionId: json['transactionId'] as String?,
    checkoutUrl: json['checkoutUrl'] as String?,
  );
}

String normalizeLaundryOrderStatus(String status) => switch (status) {
  'Pesanan diterima' ||
  'Menunggu antrean' ||
  'Pesanan Diterima' ||
  'Menunggu penyerahan cucian' ||
  'Pakaian diterima laundry' => 'Pesanan Diterima',
  'Menunggu penimbangan' => 'Menunggu Penimbangan',
  'Menunggu konfirmasi biaya' || 'Menunggu Pembayaran' => 'Menunggu Pembayaran',
  'Sedang dicuci' ||
  'Sedang dikeringkan' ||
  'Sedang disetrika' ||
  'Dalam pengerjaan' ||
  'Sedang Diproses' => 'Sedang Diproses',
  'Siap diambil' ||
  'Siap diantar' ||
  'Sedang diantar' ||
  'Sudah diambil' ||
  'Selesai' ||
  'Sudah diterima pelanggan' ||
  'Pesanan diterima pelanggan' => 'Selesai',
  'Pesanan Ditolak' || 'Ditolak' => 'Ditolak',
  'Menunggu Konfirmasi' => 'Menunggu Konfirmasi',
  _ => status,
};

class LaundryOrder {
  const LaundryOrder({
    required this.id,
    required this.customerId,
    required this.customerName,
    required this.phone,
    required this.serviceName,
    required this.quantity,
    required this.unit,
    required this.price,
    required this.total,
    required this.paid,
    required this.paymentMethod,
    required this.status,
    required this.receivedAt,
    required this.notes,
    this.address = '',
    this.handoverMethod = 'Antar Sendiri ke Laundry',
    this.pickupAddress = '',
    this.pickupNotes = '',
    this.pickupRecipientName = '',
    this.receiptMethod = 'Ambil Sendiri di Laundry',
    this.deliveryAddress = '',
    this.deliveryRecipientName = '',
    this.deliveryPhone = '',
    this.deliveryFee = 0,
    this.handoverDate,
    this.payments = const [],
    this.readyAt,
    this.pickedAt,
  });

  final String id;
  final String customerId;
  final String customerName;
  final String phone;
  final String serviceName;
  final double quantity;
  final String unit;
  final int price;
  final int total;
  final int paid;
  final String paymentMethod;
  final String status;
  final DateTime receivedAt;
  final String notes;
  final String address;
  final String handoverMethod;
  final String pickupAddress;
  final String pickupNotes;
  final String pickupRecipientName;
  final String receiptMethod;
  final String deliveryAddress;
  final String deliveryRecipientName;
  final String deliveryPhone;
  final int deliveryFee;
  final DateTime? handoverDate;
  final List<LaundryPayment> payments;
  final DateTime? readyAt;
  final DateTime? pickedAt;

  int get balance => (total - paid).clamp(0, total);
  int get change => (paid - total).clamp(0, paid);
  bool get hasWeight => quantity > 0;
  bool get isPaid => hasWeight && balance == 0;
  bool get isFinalReceiptEligible =>
      status == 'Selesai' &&
      hasWeight &&
      isPaid &&
      paymentStatus == 'Pembayaran Berhasil';
  bool get isPickupHandover => handoverMethod == 'Jemput ke Rumah';
  bool get isHomeDelivery => receiptMethod == 'Antar ke Rumah';
  String get handoverMethodCode =>
      isPickupHandover ? 'jemput_rumah' : 'antar_sendiri';
  String get receiptMethodCode =>
      isHomeDelivery ? 'antar_rumah' : 'ambil_sendiri';
  String get effectivePickupAddress =>
      pickupAddress.isNotEmpty ? pickupAddress : address;
  String get effectiveDeliveryAddress =>
      deliveryAddress.isNotEmpty ? deliveryAddress : address;
  String get paymentStatus {
    if (isPaid) return 'Pembayaran Berhasil';
    if (payments.any((payment) => payment.status == 'Menunggu Verifikasi')) {
      return 'Menunggu Verifikasi';
    }
    if (payments.any((payment) => payment.status == 'Ditolak')) {
      return 'Pembayaran Ditolak';
    }
    return 'Belum Dibayar';
  }

  LaundryOrder copyWith({
    int? paid,
    double? quantity,
    int? total,
    String? paymentMethod,
    String? status,
    String? address,
    String? handoverMethod,
    String? pickupAddress,
    String? pickupNotes,
    String? pickupRecipientName,
    String? receiptMethod,
    String? deliveryAddress,
    String? deliveryRecipientName,
    String? deliveryPhone,
    int? deliveryFee,
    DateTime? handoverDate,
    List<LaundryPayment>? payments,
    DateTime? readyAt,
    DateTime? pickedAt,
  }) => LaundryOrder(
    id: id,
    customerId: customerId,
    customerName: customerName,
    phone: phone,
    serviceName: serviceName,
    quantity: quantity ?? this.quantity,
    unit: unit,
    price: price,
    total: total ?? this.total,
    paid: paid ?? this.paid,
    paymentMethod: paymentMethod ?? this.paymentMethod,
    status: normalizeLaundryOrderStatus(status ?? this.status),
    receivedAt: receivedAt,
    notes: notes,
    address: address ?? this.address,
    handoverMethod: handoverMethod ?? this.handoverMethod,
    pickupAddress: pickupAddress ?? this.pickupAddress,
    pickupNotes: pickupNotes ?? this.pickupNotes,
    pickupRecipientName: pickupRecipientName ?? this.pickupRecipientName,
    receiptMethod: receiptMethod ?? this.receiptMethod,
    deliveryAddress: deliveryAddress ?? this.deliveryAddress,
    deliveryRecipientName: deliveryRecipientName ?? this.deliveryRecipientName,
    deliveryPhone: deliveryPhone ?? this.deliveryPhone,
    deliveryFee: deliveryFee ?? this.deliveryFee,
    handoverDate: handoverDate ?? this.handoverDate,
    payments: payments ?? this.payments,
    readyAt: readyAt ?? this.readyAt,
    pickedAt: pickedAt ?? this.pickedAt,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'customerId': customerId,
    'customerName': customerName,
    'phone': phone,
    'serviceName': serviceName,
    'quantity': quantity,
    'unit': unit,
    'price': price,
    'total': total,
    'paid': paid,
    'paymentMethod': paymentMethod,
    'status': status,
    'receivedAt': receivedAt.toIso8601String(),
    'notes': notes,
    'address': address,
    'handoverMethod': handoverMethod,
    'metode_penyerahan': handoverMethodCode,
    'pickupAddress': pickupAddress,
    'pickupNotes': pickupNotes,
    'pickupRecipientName': pickupRecipientName,
    'receiptMethod': receiptMethod,
    'metode_penerimaan': receiptMethodCode,
    'deliveryAddress': deliveryAddress,
    'deliveryRecipientName': deliveryRecipientName,
    'deliveryPhone': deliveryPhone,
    'deliveryFee': deliveryFee,
    'handoverDate': handoverDate?.toIso8601String(),
    'payments': payments.map((payment) => payment.toJson()).toList(),
    'readyAt': readyAt?.toIso8601String(),
    'pickedAt': pickedAt?.toIso8601String(),
  };

  factory LaundryOrder.fromJson(Map<String, dynamic> json) {
    final paymentJson = json['payments'] as List<dynamic>? ?? const [];
    final handoverMethod = switch (json['metode_penyerahan'] as String? ??
        json['handoverMethod'] as String? ??
        '') {
      'jemput_rumah' || 'Jemput ke Rumah' => 'Jemput ke Rumah',
      'antar_sendiri' ||
      'Antar Sendiri ke Laundry' => 'Antar Sendiri ke Laundry',
      _ => 'Antar Sendiri ke Laundry',
    };
    final receiptMethod = switch (json['metode_penerimaan'] as String? ??
        json['receiptMethod'] as String? ??
        '') {
      'antar_rumah' ||
      'Diantar ke Rumah' ||
      'Antar ke Rumah' => 'Antar ke Rumah',
      'ambil_sendiri' ||
      'Ambil di Tempat' ||
      'Ambil Sendiri di Laundry' => 'Ambil Sendiri di Laundry',
      _ => 'Ambil Sendiri di Laundry',
    };
    return LaundryOrder(
      id: json['id'] as String,
      customerId: json['customerId'] as String,
      customerName: json['customerName'] as String,
      phone: json['phone'] as String,
      serviceName: json['serviceName'] as String,
      quantity: (json['quantity'] as num).toDouble(),
      unit: json['unit'] as String,
      price: json['price'] as int,
      total: json['total'] as int,
      paid: json['paid'] as int,
      paymentMethod: json['paymentMethod'] as String,
      status: normalizeLaundryOrderStatus(json['status'] as String? ?? ''),
      receivedAt: DateTime.parse(json['receivedAt'] as String),
      notes: json['notes'] as String? ?? '',
      address: json['address'] as String? ?? '',
      handoverMethod: handoverMethod,
      pickupAddress: json['pickupAddress'] as String? ?? '',
      pickupNotes: json['pickupNotes'] as String? ?? '',
      pickupRecipientName: json['pickupRecipientName'] as String? ?? '',
      receiptMethod: receiptMethod,
      deliveryAddress: json['deliveryAddress'] as String? ?? '',
      deliveryRecipientName: json['deliveryRecipientName'] as String? ?? '',
      deliveryPhone: json['deliveryPhone'] as String? ?? '',
      deliveryFee: (json['deliveryFee'] as num?)?.toInt() ?? 0,
      handoverDate: json['handoverDate'] == null
          ? null
          : DateTime.parse(json['handoverDate'] as String),
      payments: paymentJson
          .map(
            (payment) =>
                LaundryPayment.fromJson(payment as Map<String, dynamic>),
          )
          .toList(),
      readyAt: json['readyAt'] == null
          ? null
          : DateTime.parse(json['readyAt'] as String),
      pickedAt: json['pickedAt'] == null
          ? null
          : DateTime.parse(json['pickedAt'] as String),
    );
  }
}
