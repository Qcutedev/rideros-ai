import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_guard.dart';
import '../domain/vehicle_repository.dart';
import '../domain/vehicle_summary.dart';

final vehicleRepositoryProvider = Provider<VehicleRepository>(
  (ref) => VehicleRepositoryImpl(ref.watch(apiClientProvider)),
);

class VehicleRepositoryImpl implements VehicleRepository {
  VehicleRepositoryImpl(this._dio);

  final Dio _dio;

  @override
  Future<VehicleSummary> summary() => guardApi(() async {
    final response = await _dio.get<Map<String, dynamic>>('/vehicle/summary');
    return VehicleSummary.fromJson(response.data!);
  });
}
