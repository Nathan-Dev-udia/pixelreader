/// Pilha simples para registrar páginas de origem antes de saltos maiores
/// (sumário, miniaturas, busca, links internos ou "Ir para página").
class JumpHistory {
  JumpHistory({this.maxEntries = 20});

  final int maxEntries;
  final List<int> _stack = <int>[];

  bool get isEmpty => _stack.isEmpty;
  bool get isNotEmpty => _stack.isNotEmpty;
  int? get lastPage => _stack.isEmpty ? null : _stack.last;
  int get length => _stack.length;

  /// Registra [fromPage] caso o salto para [toPage] seja maior que 1 página.
  void recordJump({required int fromPage, int? toPage}) {
    if (fromPage < 1) return;
    if (toPage != null && (toPage - fromPage).abs() <= 1) {
      return;
    }
    if (_stack.isNotEmpty && _stack.last == fromPage) {
      return;
    }
    _stack.add(fromPage);
    if (_stack.length > maxEntries) {
      _stack.removeAt(0);
    }
  }

  /// Remove e retorna a última página registrada.
  int? pop() {
    if (_stack.isEmpty) return null;
    return _stack.removeLast();
  }

  void clear() => _stack.clear();
}
