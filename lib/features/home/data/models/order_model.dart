import 'package:cloud_firestore/cloud_firestore.dart';

enum OrderStatus {
  newOrder('new'),
  acceptedByDriver('accepted_by_driver'), // السائق قبل، بانتظار الدفع
  onWay('on_way'),                       // العميل دفع، السائق في الطريق
  driverArrived('driver_arrived'),       // السائق وصل لنقطة التحميل
  loading('loading'),                    // جاري التحميل
  atDropoff('at_dropoff'),               // وصل لنقطة التنزيل
  unloading('unloading'),                // جاري التنزيل
  driverCompleted('driver_completed'),   // السائق أنهى عمله، بانتظار تأكيد العميل
  completed('completed'),                // تم الانتهاء نهائياً
  cancelled('cancelled');

  final String value;
  const OrderStatus(this.value);

  static OrderStatus fromString(String status) {
    return OrderStatus.values.firstWhere(
          (e) => e.value == status,
      orElse: () => OrderStatus.newOrder,
    );
  }
}

class OrderLocation {
  final double lat;
  final double lng;
  final String address;
  final int floor;
  final String? description;
  final String? imageUrl;
  final String? deliveryProofImage; 

  OrderLocation({
    required this.lat,
    required this.lng,
    required this.address,
    this.floor = 0,
    this.description,
    this.imageUrl,
    this.deliveryProofImage,
  });

  factory OrderLocation.fromMap(Map<String, dynamic> map) {
    return OrderLocation(
      lat: (map['lat'] as num).toDouble(),
      lng: (map['lng'] as num).toDouble(),
      address: map['address'] ?? '',
      floor: (map['floor'] as num? ?? 0).toInt(),
      description: map['description'],
      imageUrl: map['imageUrl'],
      deliveryProofImage: map['deliveryProofImage'] ?? map['proofImage'],
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'lat': lat,
      'lng': lng,
      'address': address,
      'floor': floor,
      'description': description,
      'imageUrl': imageUrl,
      'deliveryProofImage': deliveryProofImage,
    };
  }
}

class ExtraService {
  final String name;
  final double price;
  final int count;

  ExtraService({required this.name, required this.price, required this.count});

  factory ExtraService.fromMap(Map<String, dynamic> map) {
    return ExtraService(
      name: map['name'] ?? '',
      price: (map['price'] as num? ?? 0).toDouble(),
      count: (map['count'] as num? ?? 0).toInt(),
    );
  }
}

class OrderModel {
  final String id;
  final String? userId; 
  final OrderStatus status;
  final String? paymentStatus; // الحقل الجديد لمراقبة حالة الدفع (paid, failed, etc.)
  final List<OrderLocation> pickupLocations;
  final List<OrderLocation> dropoffLocations;
  final double finalTotal;
  final double totalPrice; 
  final double driverEarnings; 
  final String paymentMethod;
  final String? driverId;
  final double distanceKm;
  final String durationText;
  final List<ExtraService> selectedServices;
  final String vehicleName;
  final String? userName;
  final String? userPhone;
  final DateTime? createdAt;
  final DateTime? startedAt; 
  final String transportType;
  final String? cargoDescription;
  final List<String> cargoImages;
  final List<String> dropoffPhotos; 

  final int currentPointIndex;
  final double? driverLat;
  final double? driverLng;
  final double? remainingDistanceKm;
  final int? etaMinutes;

  final String? cancellationReason;
  final String? cancellationPhotoUrl;
  final String? cancelledBy;

  final bool photoRejected;
  final String? photoRejectionReason;

  OrderModel({
    required this.id,
    this.userId,
    required this.status,
    this.paymentStatus,
    required this.pickupLocations,
    required this.dropoffLocations,
    required this.finalTotal,
    required this.totalPrice,
    required this.driverEarnings,
    required this.paymentMethod,
    this.driverId,
    required this.distanceKm,
    required this.durationText,
    required this.selectedServices,
    required this.vehicleName,
    this.userName,
    this.userPhone,
    this.createdAt,
    this.startedAt,
    this.transportType = 'internal',
    this.cargoDescription,
    this.cargoImages = const [],
    this.dropoffPhotos = const [],
    this.currentPointIndex = 0,
    this.driverLat,
    this.driverLng,
    this.remainingDistanceKm,
    this.etaMinutes,
    this.cancellationReason,
    this.cancellationPhotoUrl,
    this.cancelledBy,
    this.photoRejected = false,
    this.photoRejectionReason,
  });

  factory OrderModel.fromFirestore(DocumentSnapshot doc) {
    Map<String, dynamic> data = doc.data() as Map<String, dynamic>;

    return OrderModel(
      id: doc.id,
      userId: data['userId'],
      status: OrderStatus.fromString(data['status'] ?? 'new'),
      paymentStatus: data['paymentStatus'],
      pickupLocations: (data['pickupLocations'] as List? ?? [])
          .map((e) => OrderLocation.fromMap(Map<String, dynamic>.from(e)))
          .toList(),
      dropoffLocations: (data['dropoffLocations'] as List? ?? [])
          .map((e) => OrderLocation.fromMap(Map<String, dynamic>.from(e)))
          .toList(),
      finalTotal: (data['finalTotal'] as num? ?? 0).toDouble(),
      totalPrice: (data['totalPrice'] ?? data['finalTotal'] as num? ?? 0).toDouble(),
      driverEarnings: (data['driverEarnings'] as num? ?? 0).toDouble(),
      paymentMethod: data['paymentMethod'] ?? '',
      driverId: data['driverId'],
      distanceKm: (data['distanceKm'] as num? ?? 0).toDouble(),
      durationText: data['durationText'] ?? '',
      selectedServices: (data['selectedServices'] as List? ?? [])
          .map((e) => ExtraService.fromMap(Map<String, dynamic>.from(e)))
          .toList(),
      vehicleName: data['vehicleName'] ?? 'غير محدد',
      userName: data['userName'] ?? data['fullName'],
      userPhone: data['userPhone'] ?? data['phone'],
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
      startedAt: (data['startedAt'] as Timestamp?)?.toDate(),
      transportType: data['transportType'] ?? 'internal',
      cargoDescription: data['cargoDescription'],
      cargoImages: List<String>.from(data['cargoImages'] ?? []),
      dropoffPhotos: List<String>.from(data['dropoffPhotos'] ?? []),
      currentPointIndex: data['currentPointIndex'] ?? 0,
      driverLat: (data['driverLat'] as num?)?.toDouble(),
      driverLng: (data['driverLng'] as num?)?.toDouble(),
      remainingDistanceKm: (data['remainingDistanceKm'] as num?)?.toDouble(),
      etaMinutes: data['etaMinutes'] as int?,
      cancellationReason: data['cancellationReason'],
      cancellationPhotoUrl: data['cancellationPhotoUrl'],
      cancelledBy: data['cancelledBy'],
      photoRejected: data['photoRejected'] ?? false,
      photoRejectionReason: data['photoRejectionReason'],
    );
  }
}
