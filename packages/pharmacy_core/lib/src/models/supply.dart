import '../json.dart';

/// A product on an order to a wholesaler, as it was called on that day.
final class PurchaseLine {
  const PurchaseLine({
    required this.productId,
    required this.name,
    this.pack = '',
    required this.qty,
    this.came = 0,
  });

  factory PurchaseLine.fromJson(Json j) => PurchaseLine(
    productId: j.str('productId'),
    name: j.str('name'),
    pack: j.str('pack', or: ''),
    qty: j.integer('qty'),
    came: j.integer('came', or: 0),
  );

  final String productId;
  final String name;
  final String pack;

  /// Packs that were ordered.
  final int qty;

  /// Packs that were in the box. None before somebody has unpacked it.
  final int came;

  Json toJson() => {
    'productId': productId,
    'name': name,
    if (pack.isNotEmpty) 'pack': pack,
    'qty': qty,
    if (came != 0) 'came': came,
  };

  PurchaseLine copyWith({String? productId, String? name, String? pack, int? qty, int? came}) =>
      PurchaseLine(
        productId: productId ?? this.productId,
        name: name ?? this.name,
        pack: pack ?? this.pack,
        qty: qty ?? this.qty,
        came: came ?? this.came,
      );
}

/// What the shop has ordered from a wholesaler. It waits until somebody has unpacked the box.
final class Purchase implements Entity {
  const Purchase({
    required this.id,
    required this.number,
    this.supplier = '',
    required this.lines,
    required this.createdAt,
    this.byName = '',
    this.arrivedAt,
    this.arrivedBy = '',
  });

  factory Purchase.fromJson(Json j) => Purchase(
    id: j.str('id'),
    number: j.str('number'),
    supplier: j.str('supplier', or: ''),
    lines: j.list('lines', PurchaseLine.fromJson),
    createdAt: j.date('createdAt'),
    byName: j.str('byName', or: ''),
    arrivedAt: j.dateOrNull('arrivedAt'),
    arrivedBy: j.str('arrivedBy', or: ''),
  );

  @override
  final String id;

  /// What people call it, such as "S-101".
  final String number;

  /// Who sends it. May be empty.
  final String supplier;
  final List<PurchaseLine> lines;
  final DateTime createdAt;

  /// Who wrote it.
  final String byName;

  /// When it went on the shelves. Null while the shop waits for it.
  final DateTime? arrivedAt;

  /// Who unpacked it. Empty until then.
  final String arrivedBy;

  bool get hasArrived => arrivedAt != null;

  /// What was not in the box, or not all of it.
  List<PurchaseLine> get missing => hasArrived ? [...lines.where((l) => l.came < l.qty)] : const [];

  @override
  Json toJson() => {
    'id': id,
    'number': number,
    if (supplier.isNotEmpty) 'supplier': supplier,
    'lines': [for (final e in lines) e.toJson()],
    'createdAt': createdAt.millisecondsSinceEpoch,
    if (byName.isNotEmpty) 'byName': byName,
    if (arrivedAt != null) 'arrivedAt': arrivedAt!.millisecondsSinceEpoch,
    if (arrivedBy.isNotEmpty) 'arrivedBy': arrivedBy,
  };

  /// Nullable fields take a closure so they can be cleared: `copyWith(arrivedAt: () => null)`.
  Purchase copyWith({
    String? id,
    String? number,
    String? supplier,
    List<PurchaseLine>? lines,
    DateTime? createdAt,
    String? byName,
    DateTime? Function()? arrivedAt,
    String? arrivedBy,
  }) => Purchase(
    id: id ?? this.id,
    number: number ?? this.number,
    supplier: supplier ?? this.supplier,
    lines: lines ?? this.lines,
    createdAt: createdAt ?? this.createdAt,
    byName: byName ?? this.byName,
    arrivedAt: arrivedAt == null ? this.arrivedAt : arrivedAt(),
    arrivedBy: arrivedBy ?? this.arrivedBy,
  );
}
