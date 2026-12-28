/// 馋度档位：记的是吃完以后自己还有多想再吃，和数据库整数一一对应。
const Map<int, String> verdictLabels = <int, String>{
  3: '还馋',
  2: '对味',
  1: '解馋',
  0: '没对上口',
};

/// 录入时的展示顺序：从最馋到最解馋。
const List<int> verdictOptions = <int>[3, 2, 1, 0];

String? verdictLabel(int? verdict) =>
    verdict == null ? null : verdictLabels[verdict];

class Dish {
  const Dish({
    this.id,
    required this.name,
    this.verdict,
    this.note,
    this.photoPath,
  });

  final int? id;
  final String name;
  final int? verdict;
  final String? note;

  /// 只存相对路径；照片文件本身留在文档目录/photos。
  final String? photoPath;

  factory Dish.fromRow(Map<String, Object?> row) {
    return Dish(
      id: row['id'] as int?,
      name: row['name'] as String,
      verdict: row['verdict'] as int?,
      note: row['note'] as String?,
      photoPath: row['photo_path'] as String?,
    );
  }
}

class Shop {
  const Shop({
    this.id,
    required this.name,
    this.lat,
    this.lng,
    this.address,
    this.category,
    this.verdict,
    this.note,
    this.tablePhotoPath,
    this.companions = const <String>[],
    this.dishes = const <Dish>[],
    this.createdAt,
  });

  final int? id;
  final String name;

  /// 阶段 1 还没接地图，坐标允许为空；不用 (0,0) 冒充真实位置。
  final double? lat;
  final double? lng;
  final String? address;
  final String? category;
  final int? verdict;
  final String? note;

  /// 整顿饭的一张选填同席照，同样只存 `photos/…` 相对路径。
  final String? tablePhotoPath;

  /// 那天和谁吃的，去重保序；只留在这台手机里，不进席帖。
  final List<String> companions;
  final List<Dish> dishes;

  /// 记录创建时的毫秒时间戳（只读投影）；旧库行或未落库对象可为空。
  final int? createdAt;
}
