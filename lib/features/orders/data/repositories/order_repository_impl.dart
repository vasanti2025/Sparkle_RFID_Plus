import '../../../../core/error/exceptions.dart';
import '../../../../core/error/failures.dart';
import '../../../../core/session/app_session.dart';
import '../../../../core/utils/result.dart';
import '../../../quotation/domain/entities/customer_record.dart';
import '../../../quotation/domain/entities/quotation_detail.dart';
import '../../../quotation/domain/entities/stock_item.dart';
import '../../domain/entities/order_record.dart';
import '../../domain/repositories/order_repository.dart';
import '../datasources/order_remote_data_source.dart';
import '../order_list_index.dart';
import '../order_outbox.dart';

class OrderRepositoryImpl implements OrderRepository {
  OrderRepositoryImpl(this._remote) : orders = OrderListIndex(_remote);

  final OrderRemoteDataSource _remote;
  final OrderListIndex orders;
  final OrderOutbox _outbox = OrderOutbox();
  var _savedOnDevice = false;
  Future<int>? _syncFlight;

  @override
  bool get savedOnDevice => _savedOnDevice;

  @override
  Future<void> warmOrders(
    String clientCode,
    void Function() onRows, {
    bool refresh = false,
  }) async {
    if (orders.clientCode != clientCode || !orders.serverLoaded) {
      await _outbox.restore(clientCode, orders);
      if (orders.rows.isNotEmpty) onRows();
    }
    await syncQueued(refreshList: false);
    try {
      await orders.warm(clientCode, onRows, refresh: refresh);
      await _outbox.apply(clientCode, orders);
      await _outbox.remember(clientCode, orders.rows);
      onRows();
    } catch (error) {
      await _outbox.restore(clientCode, orders);
      final message = error is ServerException ? error.message : '$error';
      if (orders.rows.isNotEmpty || _offline(message)) {
        onRows();
        return;
      }
      rethrow;
    }
  }

  @override
  Future<int> syncQueued({bool refreshList = true}) {
    final existing = _syncFlight;
    if (existing != null) return existing;
    final run = _syncBody(refreshList: refreshList).whenComplete(() => _syncFlight = null);
    _syncFlight = run;
    return run;
  }

  Future<int> _syncBody({required bool refreshList}) async {
    final code = AppSession.clientCode.trim();
    if (code.isEmpty || AppSession.token.isEmpty) return 0;
    if (await _outbox.count(code) == 0) return 0;
    final uploaded = await _outbox.flush(code, _remote, orders);
    if (refreshList && uploaded > 0 && orders.clientCode == code) {
      try {
        await orders.warm(code, orders.listener ?? () {}, refresh: true);
        await _outbox.apply(code, orders);
        await _outbox.remember(code, orders.rows);
        orders.notify();
      } catch (_) {
        await _outbox.apply(code, orders);
        orders.notify();
      }
    }
    return _outbox.count(code);
  }

  @override
  List<OrderRecord> ordersMatching(String clientCode, String query) {
    if (orders.clientCode != clientCode) return const [];
    return orders.filter(query);
  }

  @override
  QuotationDetail? detailFor(int id) {
    final row = orders.find(id);
    if (row == null) return null;
    return _remote.detailFrom(row);
  }

  @override
  void rememberCustomer({required String number, required String customerName}) {
    orders.remember(number: number, customerName: customerName);
  }

  @override
  Future<Map<String, double>> dailyRates(String clientCode) {
    return _remote.dailyRates(clientCode);
  }

  @override
  Future<Result<bool>> deleteOrder({
    required String clientCode,
    required int id,
  }) {
    return _guard(() async {
      var target = id;
      if (id < 0) {
        final resolved = await _outbox.resolveUploaded(clientCode, id, orders, _remote);
        final done = await _outbox.doneNumber(clientCode, id);
        await _outbox.dropLocal(clientCode, id);
        orders.remove(id);
        if (resolved != null) {
          await _outbox.clearDone(clientCode, id);
          target = resolved.id;
        } else if (done != null) {
          await _outbox.clearDone(clientCode, id);
          await _outbox.holdDeleteNumber(clientCode, done);
          return true;
        } else {
          return true;
        }
      }
      try {
        await _remote.deleteOrder(clientCode: clientCode, id: target);
        orders.remove(target);
        await _outbox.dropServer(clientCode, target);
        await _outbox.forget(clientCode, target);
        return true;
      } on ServerException catch (error) {
        if (!_offline(error.message)) rethrow;
        await _outbox.holdDelete(clientCode, target);
        orders.remove(target);
        return true;
      } catch (error) {
        if (!_offline('$error')) rethrow;
        await _outbox.holdDelete(clientCode, target);
        orders.remove(target);
        return true;
      }
    });
  }

  @override
  Future<Result<String>> saveOrder({
    required String clientCode,
    required CustomerRecord customer,
    required List<StockItem> items,
    required bool gstApplied,
    required double gstRate,
    double discount = 0,
    DateTime? orderDate,
    DateTime? deliveryDate,
    int id = 0,
    String number = '',
    Map<String, dynamic> source = const {},
  }) {
    return _guard(() async {
      _savedOnDevice = false;
      var saveId = id;
      var saveNumber = number;
      var serverNumber = '';
      if (saveId < 0) {
        final resolved = await _outbox.resolveUploaded(clientCode, saveId, orders, _remote);
        if (resolved != null) {
          await _outbox.clearDone(clientCode, saveId);
          saveId = resolved.id;
          saveNumber = resolved.number;
        } else {
          serverNumber = await _outbox.doneNumber(clientCode, id) ?? '';
        }
      }
      if (serverNumber.isNotEmpty) {
        _savedOnDevice = true;
        return _outbox.holdSave(
          client: clientCode,
          customer: customer,
          items: items,
          gstApplied: gstApplied,
          gstRate: gstRate,
          discount: discount,
          orderDate: orderDate,
          deliveryDate: deliveryDate,
          id: id,
          number: number,
          serverNumber: serverNumber,
          source: source,
          index: orders,
        );
      }
      final apiId = saveId < 0 ? 0 : saveId;
      final apiNumber = apiId > 0 ? saveNumber : '';
      try {
        final saved = await _remote.saveOrder(
          clientCode: clientCode,
          customer: customer,
          items: items,
          gstApplied: gstApplied,
          gstRate: gstRate,
          discount: discount,
          orderDate: orderDate,
          deliveryDate: deliveryDate,
          id: apiId,
          number: apiNumber,
          source: source,
        );
        await _outbox.dropSave(clientCode, saveId, saveNumber);
        if (id < 0) orders.remove(id);
        return saved;
      } on ServerException catch (error) {
        if (!_offline(error.message)) rethrow;
        _savedOnDevice = true;
        return _outbox.holdSave(
          client: clientCode,
          customer: customer,
          items: items,
          gstApplied: gstApplied,
          gstRate: gstRate,
          discount: discount,
          orderDate: orderDate,
          deliveryDate: deliveryDate,
          id: saveId,
          number: saveNumber,
          serverNumber: '',
          source: source,
          index: orders,
        );
      } catch (error) {
        if (!_offline('$error')) rethrow;
        _savedOnDevice = true;
        return _outbox.holdSave(
          client: clientCode,
          customer: customer,
          items: items,
          gstApplied: gstApplied,
          gstRate: gstRate,
          discount: discount,
          orderDate: orderDate,
          deliveryDate: deliveryDate,
          id: saveId,
          number: saveNumber,
          serverNumber: '',
          source: source,
          index: orders,
        );
      }
    });
  }

  bool _offline(String message) {
    final text = message.toLowerCase();
    return text.contains('socket') ||
        text.contains('network') ||
        text.contains('host') ||
        text.contains('timed out') ||
        text.contains('timeout') ||
        text.contains('connection') ||
        text.contains('internet') ||
        text.contains('clientexception');
  }

  Future<Result<T>> _guard<T>(Future<T> Function() action) async {
    try {
      return Success(await action());
    } on ServerException catch (error) {
      return Error(ServerFailure(error.message));
    } catch (error) {
      return Error(ServerFailure(error.toString()));
    }
  }
}
