/// D4: Savitzky-Golay smoothing and derivative, on the real timestamps.
///
/// Mirror of `lab/posecoach/savgol.py`: at each sample, a parabola fitted by least squares to
/// the nearest visible samples. Used by the review only (E4), to draw a speed; the counting
/// and the speed loss keep their own measures. Concept: docs/concepts/20-savitzky-golay.md.
library;

/// Gaussian elimination with partial pivoting on a 3 x 3 system; null if singular.
List<double>? _solve3(List<List<double>> a) {
  for (var col = 0; col < 3; col++) {
    var pivot = col;
    for (var r = col + 1; r < 3; r++) {
      if (a[r][col].abs() > a[pivot][col].abs()) pivot = r;
    }
    if (a[pivot][col].abs() < 1e-12) return null;
    final swap = a[col];
    a[col] = a[pivot];
    a[pivot] = swap;
    for (var r = col + 1; r < 3; r++) {
      final f = a[r][col] / a[col][col];
      for (var c = col; c < 4; c++) {
        a[r][c] -= f * a[col][c];
      }
    }
  }
  final x = [0.0, 0.0, 0.0];
  for (var r = 2; r >= 0; r--) {
    var rest = 0.0;
    for (var c = r + 1; c < 3; c++) {
      rest += a[r][c] * x[c];
    }
    x[r] = (a[r][3] - rest) / a[r][r];
  }
  return x;
}

/// Smoothed values and slopes (units per second) at every sample; null where missing.
({List<double?> smooth, List<double?> slope}) savgol(
  List<double> times,
  List<double?> values,
  int window,
) {
  final smooth = List<double?>.filled(values.length, null);
  final slope = List<double?>.filled(values.length, null);
  final seen = [
    for (var i = 0; i < values.length; i++)
      if (values[i] != null) i,
  ];
  if (seen.length < window || seen.length < 3) {
    return (smooth: smooth, slope: slope);
  }
  for (var k = 0; k < seen.length; k++) {
    final i = seen[k];
    var start = k - window ~/ 2;
    if (start < 0) start = 0;
    if (start > seen.length - window) start = seen.length - window;
    final sums = List.filled(5, 0.0), rhs = List.filled(3, 0.0);
    for (var m = start; m < start + window; m++) {
      final d = times[seen[m]] - times[i], v = values[seen[m]]!;
      var p = 1.0;
      for (var n = 0; n < 5; n++) {
        sums[n] += p;
        if (n < 3) rhs[n] += p * v;
        p *= d;
      }
    }
    final fit = _solve3([
      for (var r = 0; r < 3; r++) [sums[r], sums[r + 1], sums[r + 2], rhs[r]],
    ]);
    if (fit != null) {
      smooth[i] = fit[0];
      slope[i] = fit[1];
    }
  }
  return (smooth: smooth, slope: slope);
}
