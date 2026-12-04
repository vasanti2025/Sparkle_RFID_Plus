import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/constants/app_strings.dart';
import '../../../../core/network/api_debug_log.dart';
import '../../../../core/network/api_host.dart';
import '../../domain/entities/product_sync_progress.dart';

abstract class ProductRemoteDataSource {
  Stream<ProductSyncProgress> sync({
    required String token,
    required String clientCode,
    required int roleId,
    required List<int> branchIds,
    required Directory directory,
  });

  /// Reads TotalCount from the start of the catalogue response, then stops.
  Future<int?> labelledStockCount({
    required String token,
    required String clientCode,
    required int roleId,
    required List<int> branchIds,
  });
}

class ProductRemoteDataSourceImpl implements ProductRemoteDataSource {
  ProductRemoteDataSourceImpl({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: AppConstants.qaBaseUrl,
              connectTimeout: const Duration(seconds: 60),
              receiveTimeout: const Duration(minutes: 10),
              sendTimeout: const Duration(minutes: 2),
            ),
          );

  final Dio _dio;

  @override
  Future<int?> labelledStockCount({
    required String token,
    required String clientCode,
    required int roleId,
    required List<int> branchIds,
  }) async {
    final cancel = CancelToken();
    int? count;
    try {
      _dio.options.baseUrl = ApiHost.base;
      final payload = {
        'ClientCode': clientCode,
        'RoleId': roleId,
        'ReturnAll': true,
        if (roleId != 1 && branchIds.isNotEmpty) 'branchIds': branchIds,
      };
      final response = await _dio.post<ResponseBody>(
        AppConstants.productSyncPath,
        data: payload,
        cancelToken: cancel,
        options: Options(
          responseType: ResponseType.stream,
          headers: {
            Headers.contentTypeHeader: Headers.jsonContentType,
            if (token.isNotEmpty) 'Authorization': 'Bearer $token',
          },
          receiveTimeout: const Duration(seconds: 40),
        ),
      );
      final body = response.data;
      if (body == null) return null;
      final buffer = StringBuffer();
      await for (final bytes in body.stream) {
        buffer.write(utf8.decode(bytes, allowMalformed: true));
        final text = buffer.toString();
        final match = RegExp(r'"TotalCount"\s*:\s*(\d+)').firstMatch(text);
        if (match != null) {
          count = int.tryParse(match.group(1) ?? '');
          break;
        }
        if (text.length > 65536) break;
      }
      debugApiBox(
        method: 'POST',
        url: '${_dio.options.baseUrl}${AppConstants.productSyncPath}',
        payload: payload,
        status: response.statusCode,
        response: {'TotalCount': count, 'note': 'stream body, first chunk only'},
      );
    } on DioException {
      return count;
    } catch (_) {
      return count;
    } finally {
      if (!cancel.isCancelled) cancel.cancel();
    }
    return count;
  }

  @override
  Stream<ProductSyncProgress> sync({
    required String token,
    required String clientCode,
    required int roleId,
    required List<int> branchIds,
    required Directory directory,
  }) {
    final controller = StreamController<ProductSyncProgress>();
    unawaited(
      _run(
        controller: controller,
        token: token,
        clientCode: clientCode,
        roleId: roleId,
        branchIds: branchIds,
        directory: directory,
      ),
    );
    return controller.stream;
  }

  Future<void> _run({
    required StreamController<ProductSyncProgress> controller,
    required String token,
    required String clientCode,
    required int roleId,
    required List<int> branchIds,
    required Directory directory,
  }) async {
    var lastEmit = 0;

    void emit(ProductSyncProgress progress, {bool force = false}) {
      if (controller.isClosed) return;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (!force && now - lastEmit < 160) return;
      lastEmit = now;
      controller.add(progress);
    }

    try {
      emit(
        const ProductSyncProgress(message: AppStrings.syncingRfid, fraction: 0),
        force: true,
      );
      try {
        await _download(
          path: AppConstants.rfidSyncPath,
          file: File('${directory.path}/rfid.json'),
          token: token,
          body: {'ClientCode': clientCode},
          onProgress: (received, total) {
            final fraction = total > 0 ? (received / total) * 0.15 : null;
            emit(
              ProductSyncProgress(
                message: AppStrings.syncingRfid,
                fraction: fraction,
                received: received,
                total: total,
              ),
            );
          },
        );
      } catch (_) {
        // RFID tags are optional. Labelled stock is the product download.
      }
      emit(
        const ProductSyncProgress(
          message: AppStrings.downloadingProducts,
          fraction: 0.15,
        ),
        force: true,
      );
      await _download(
        path: AppConstants.productSyncPath,
        file: File('${directory.path}/labelled_stocks.json'),
        token: token,
        body: {
          'ClientCode': clientCode,
          'RoleId': roleId,
          'ReturnAll': true,
          if (roleId != 1 && branchIds.isNotEmpty) 'branchIds': branchIds,
        },
        onProgress: (received, total) {
          final fraction = total > 0 ? 0.15 + (received / total) * 0.85 : null;
          emit(
            ProductSyncProgress(
              message: total > 0
                  ? AppStrings.downloadingProducts
                  : '${AppStrings.downloadingProducts} ${_size(received)}',
              fraction: fraction,
              received: received,
              total: total,
            ),
          );
        },
      );
      emit(
        const ProductSyncProgress(
          message: AppStrings.syncComplete,
          fraction: 1,
          completed: true,
        ),
        force: true,
      );
    } on DioException catch (error) {
      emit(
        ProductSyncProgress(
          message: _dioMessage(error),
          fraction: 0,
          failed: true,
        ),
        force: true,
      );
    } catch (_) {
      emit(
        const ProductSyncProgress(
          message: AppStrings.syncFailed,
          fraction: 0,
          failed: true,
        ),
        force: true,
      );
    } finally {
      await controller.close();
    }
  }

  Future<void> _download({
    required String path,
    required File file,
    required String token,
    required Map<String, dynamic> body,
    required void Function(int received, int total) onProgress,
  }) async {
    try {
      _dio.options.baseUrl = ApiHost.base;
      await _dio.download(
        path,
        file.path,
        data: body,
        options: Options(
          method: 'POST',
          headers: {
            Headers.contentTypeHeader: Headers.jsonContentType,
            if (token.isNotEmpty) 'Authorization': 'Bearer $token',
          },
        ),
        onReceiveProgress: onProgress,
      );
      debugApiBox(
        method: 'POST',
        url: '${_dio.options.baseUrl}$path',
        payload: body,
        status: 200,
        response: {'saved': file.path, 'bytes': await file.length()},
      );
    } catch (error) {
      debugApiBox(
        method: 'POST',
        url: '${_dio.options.baseUrl}$path',
        payload: body,
        error: error,
      );
      if (await file.exists()) {
        await file.delete();
      }
      rethrow;
    }
  }

  String _dioMessage(DioException error) {
    if (error.type == DioExceptionType.connectionError ||
        error.type == DioExceptionType.unknown) {
      return AppStrings.noInternet;
    }
    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.sendTimeout) {
      return AppStrings.connectionTimedOut;
    }
    return AppStrings.syncFailed;
  }

  String _size(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
