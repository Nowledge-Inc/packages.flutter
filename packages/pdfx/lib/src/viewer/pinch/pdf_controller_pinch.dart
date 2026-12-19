part of 'pdf_view_pinch.dart';

/// Pages control
class PdfControllerPinch extends TransformationController
    with BasePdfController {
  PdfControllerPinch({
    required this.document,
    this.initialPage = 1,
    this.viewportFraction = 1.0,
  }) : assert(viewportFraction > 0.0);

  @override
  final ValueNotifier<PdfLoadingState> loadingState =
      ValueNotifier(PdfLoadingState.loading);

  /// Document future for showing in [PdfViewPinch]
  Future<PdfDocument> document;

  /// The page to show when first creating the [PdfViewPinch].
  late int initialPage;

  int? _pendingInitialPage;

  /// The page a navigation asked for before the pages were laid out
  /// ([animateToPage] keeps it; the first layout goes there).
  int? _pageAskedBeforeLayout;

  /// Takes [_pageAskedBeforeLayout], leaving null.
  int? _takePageAskedBeforeLayout() {
    final value = _pageAskedBeforeLayout;
    _pageAskedBeforeLayout = null;
    return value;
  }

  int? get pendingInitialPage {
    final value = _pendingInitialPage;
    _pendingInitialPage = null;
    return value;
  }

  /// The fraction of the viewport that each page should occupy.
  ///
  /// Defaults to 1.0, which means each page fills the viewport in the scrolling
  /// direction.
  final double viewportFraction;

  _PdfViewPinchState? _state;
  PdfDocument? _document;

  // Provide document progress.
  // document start documentProgress = 0.0,
  // document end documentProgress = 1.0,
  double _documentProgress = 0;
  double get documentProgress => _documentProgress;

  /// Actual page number wrapped with ValueNotifier
  @override
  late final ValueNotifier<int> pageListenable = ValueNotifier(initialPage);

  /// Get the current page number by obtaining
  /// the page that has the largest area from [visiblePages].
  @override
  int get page {
    MapEntry<int, double>? max;
    for (final v in visiblePages.entries) {
      if (max == null || max.value < v.value) {
        max = v;
      }
    }
    return max?.key ?? initialPage;
  }

  late int _prevPage = initialPage;

  @override
  int? get pagesCount => _document?.pagesCount;

  /// Get page location. If the page is out of view,
  ///
  /// Returns null while the pages are not laid out yet: [_loadDocument] adds
  /// them only after reading every page, and a page navigation (for example
  /// [nextPage]) can come in meanwhile ([animateToPage] keeps that page for
  /// the first layout). Also null for a page that does not exist, so
  /// [calculatePageFitMatrix] gives no destination instead of throwing a
  /// RangeError.
  Rect? getPageRect(int pageNumber) {
    final pages = _state?._pages;
    if (pages == null || pageNumber < 1 || pageNumber > pages.length) {
      return null;
    }
    return pages[pageNumber - 1].rect;
  }

  /// Load document
  Future<void> loadDocument(
    Future<PdfDocument> documentFuture, {
    int initialPage = 1,
  }) {
    loadingState.value = PdfLoadingState.loading;
    return _loadDocument(documentFuture, initialPage: initialPage);
  }

  Future<void> _loadDocument(
    Future<PdfDocument> documentFuture, {
    int initialPage = 1,
  }) async {
    assert(_state != null);

    try {
      _state?._releasePages();
      _pageAskedBeforeLayout = null;

      _document = await documentFuture;

      _state!._pages.clear();
      // Read every page's size up front. Laying all pages out with the size
      // of the first page and correcting each one only when it came near the
      // view re-laid out the whole document under the current matrix: a wider
      // page made every page narrower, so a zoomed view jumped elsewhere.
      //
      // The first page must load, as before. Any other page that fails here
      // keeps the size of the first page and is read again when it comes
      // near the view, as before, so a broken page fails the same way it did.
      final firstPage = await _document!.getPage(1, autoCloseAndroid: true);
      final otherPages = await Future.wait([
        for (int i = 1; i < _document!.pagesCount; i++)
          _document!
              .getPage(i + 1, autoCloseAndroid: true)
              .then<PdfPage?>((page) => page, onError: (Object _) => null),
      ]);
      if (_state == null) {
        return;
      }
      final firstPageSize = Size(firstPage.width, firstPage.height);
      final List<_PdfPageState> pages = [];
      final pdfPages = <PdfPage?>[firstPage, ...otherPages];
      for (int i = 0; i < pdfPages.length; i++) {
        final pdfPage = pdfPages[i];
        if (pdfPage == null) {
          pages.add(_PdfPageState._(pageNumber: i + 1, pageSize: firstPageSize));
          continue;
        }
        pages.add(_PdfPageState._(
          pageNumber: i + 1,
          pageSize: Size(pdfPage.width, pdfPage.height),
        )
          ..pdfPage = pdfPage
          ..status = _PdfPageLoadingStatus.initialized);
      }
      _state!._firstControllerAttach = true;
      _state!._pages.addAll(pages);

      if (initialPage > 1) {
        _pendingInitialPage = initialPage;
      }

      loadingState.value = PdfLoadingState.success;
    } catch (error) {
      _state!._loadingError =
          error is Exception ? error : Exception('Unknown error');
      loadingState.value = PdfLoadingState.error;
    }
  }

  /// Associate a [_PdfViewPinchState] to the controller.
  void _setViewerState(_PdfViewPinchState? state) {
    _state = state;
    if (_state != null) {
      notifyListeners();
    }
  }

  void _attach(_PdfViewPinchState pdfViewState) {
    if (_state != null) {
      return;
    }

    _state = pdfViewState;

    addListener(() {
      if (page != _prevPage) {
        _state!.widget.onPageChanged?.call(page);
        pageListenable.value = page;
        _prevPage = page;
      }
    });

    if (_document == null) {
      _loadDocument(document, initialPage: initialPage);
    }
  }

  /// Changes which page is displayed in the controlled [PdfView].
  ///
  /// Jumps the page position from its current value to the given value,
  /// without animation, and without checking if the new value is in range.
  void jumpToPage(int page) => animateToPage(
        pageNumber: page + 1,
        duration: Duration.zero,
        curve: Curves.linear,
      );

  /// Go to the destination specified by the matrix.
  /// To go to a specific page, use [animateToPage] method or use
  ///  [calculatePageFitMatrix] method to calculate the page location matrix.
  /// If [destination] is null, the method does nothing.
  Future<void> goTo({
    Matrix4? destination,
    Duration duration = const Duration(milliseconds: 200),
    Curve curve = Curves.easeInOut,
  }) =>
      _state!._goTo(
        destination: destination,
        duration: duration,
        curve: curve,
      );

  /// Go to the specified page.
  ///
  /// Before the pages are laid out, the page is kept and the first layout
  /// goes there (a later call replaces it). Dropping it would leave the view
  /// on the first page while the caller already shows the page it asked for.
  Future<void> animateToPage({
    required int pageNumber,
    double? padding,
    Duration duration = const Duration(milliseconds: 500),
    Curve curve = Curves.easeInOut,
  }) {
    if (pageNumber < 1 || pageNumber > _document!.pagesCount) {
      return Future.value();
    }
    if (getPageRect(pageNumber) == null) {
      _pageAskedBeforeLayout = pageNumber;
      return Future.value();
    }
    _pageAskedBeforeLayout = null;

    return goTo(
      destination: calculatePageFitMatrix(
        pageNumber: pageNumber,
        padding: padding,
      ),
      duration: duration,
    );
  }

  /// Animates the controlled [PdfViewPinch] to the next page.
  ///
  /// The animation lasts for the given duration and follows the given curve.
  /// The returned [Future] resolves when the animation completes.
  ///
  /// The `duration` and `curve` arguments must not be null.
  ///
  /// Before the pages are laid out, counts from the page an earlier call
  /// asked for (see [animateToPage]), so pressing twice asks for two pages on.
  Future<void> nextPage({
    required Duration duration,
    required Curve curve,
  }) =>
      animateToPage(
        pageNumber: (_pageAskedBeforeLayout ?? page) + 1,
        duration: duration,
        curve: curve,
      );

  /// Animates the controlled [PdfViewPinch] to the previous page.
  ///
  /// The animation lasts for the given duration and follows the given curve.
  /// The returned [Future] resolves when the animation completes.
  ///
  /// The `duration` and `curve` arguments must not be null.
  ///
  /// Counts like [nextPage] before the pages are laid out.
  Future<void> previousPage({
    required Duration duration,
    required Curve curve,
  }) =>
      animateToPage(
        pageNumber: (_pageAskedBeforeLayout ?? page) - 1,
        duration: duration,
        curve: curve,
      );

  /// Current view rectangle.
  /// If the controller is not ready([PdfViewPinch]), the property
  ///  throws an exception.
  Rect get viewRect => Rect.fromLTWH(
        -value.row0[3],
        -value.row1[3],
        _state!._lastViewSize!.width,
        _state!._lastViewSize!.height,
      );

  /// Current view zoom ratio.
  double get zoomRatio => value.row0[0];

  /// Get list of the page numbers of the pages visible inside the viewport.
  /// The map keys are the page numbers.
  /// And each page number is associated to the page area (width x height)
  ///  exposed to the viewport;
  Map<int, double> get visiblePages => _state!._visiblePages;

  /// Calculate the matrix that corresponding to the page position.
  Matrix4? calculatePageFitMatrix({required int pageNumber, double? padding}) {
    final rect = getPageRect(pageNumber)?.inflate(padding ?? _state!._padding);
    if (rect == null) {
      return null;
    }
    final scale = _state!._lastViewSize!.width / rect.width;
    final left = max(
        0.0,
        min(
          rect.left,
          _state!._docSize!.width - _state!._lastViewSize!.width,
        ));
    final top = max(
        0.0,
        min(
          rect.top,
          _state!._docSize!.height - _state!._lastViewSize!.height,
        ));
    return Matrix4.compose(
      math64.Vector3(-left, -top, 0),
      math64.Quaternion.identity(),
      math64.Vector3(scale, scale, 1),
    );
  }

  void _detach() {
    _state = null;
  }
}

enum _PdfPageLoadingStatus {
  notInitialized,
  initializing,
  initialized,
  pageLoading,
  pageLoaded,
  disposed
}

/// Internal page control structure.
class _PdfPageState {
  _PdfPageState._({
    required this.pageNumber,
    required this.pageSize,
  });

  /// Page number (started at 1).
  final int pageNumber;

  /// [PdfPage] corresponding to the page if available.
  late final PdfPage pdfPage;

  /// Where the page is layed out if available. It can be null to not show
  /// in the view.
  Rect? rect;

  /// Size at 72-dpi. During the initialization, the size may be just a
  ///  copy of the size of the first page.
  Size pageSize;

  /// Preview image of the page rendered at low resolution.
  PdfPageTexture? preview;

  /// Relative position of the realSize overlay. null to not show
  /// realSize overlay.
  Rect? realSizeOverlayRect;

  /// realSize overlay.
  PdfPageTexture? realSize;

  /// Whether the page is visible within the view or not.
  bool isVisibleInsideView = false;

  _PdfPageLoadingStatus status = _PdfPageLoadingStatus.notInitialized;

  final _previewNotifier = ValueNotifier<int>(0);
  final _realSizeNotifier = ValueNotifier<int>(0);

  void updatePreview() {
    if (status != _PdfPageLoadingStatus.disposed) {
      _previewNotifier.value++;
    }
  }

  void _updateRealSizeOverlay() {
    if (status != _PdfPageLoadingStatus.disposed) {
      _realSizeNotifier.value++;
    }
  }

  bool releaseRealSize() {
    realSize?.dispose();
    realSize = null;
    return true;
  }

  /// Release allocated textures.
  /// It's always safe to call the method. If all the textures were already
  ///  released, the method does nothing.
  /// Returns true if textures are really released; otherwise if the method
  /// does nothing and returns false.
  bool releaseTextures() => _releaseTextures(_PdfPageLoadingStatus.initialized);

  bool _releaseTextures(_PdfPageLoadingStatus newStatus) {
    preview?.dispose();
    preview = null;
    releaseRealSize();
    status = newStatus;
    return true;
  }

  void dispose() {
    _releaseTextures(_PdfPageLoadingStatus.disposed);
    _previewNotifier.dispose();
    _realSizeNotifier.dispose();
  }
}
