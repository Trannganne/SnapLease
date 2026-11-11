import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:rentcam/features/explore/bloc/explore_bloc.dart';
import 'package:rentcam/features/explore/bloc/explore_event.dart';
import 'package:rentcam/features/explore/bloc/explore_state.dart';
import 'helpers/home_explore_fakes.dart';

Future<void> criteria(ExploreBloc bloc, ExploreCriteriaChanged event) async {
  final done = bloc.stream.firstWhere(
    (state) =>
        state.status == ExploreStatus.success ||
        state.status == ExploreStatus.failure,
  );
  bloc.add(event);
  await done;
}

void main() {
  test(
    'search, category, brand and branch edits preserve other server criteria; null clears one field',
    () async {
      final repo = ExploreCatalogFake();
      final bloc = ExploreBloc(repository: repo);
      addTearDown(bloc.close);
      await criteria(
        bloc,
        const ExploreCriteriaChanged(
          keyword: 'camera',
          categoryId: 'CATEGORY_0',
          brandId: 'OFFLINE_BRAND',
          branchId: 'OFFLINE_BRANCH',
        ),
      );
      await criteria(
        bloc,
        const ExploreCriteriaChanged(categoryId: 'CATEGORY_1'),
      );
      expect(repo.requests.last, (
        keyword: 'camera',
        category: 'CATEGORY_1',
        brand: 'OFFLINE_BRAND',
        branch: 'OFFLINE_BRANCH',
        page: 1,
      ));
      await criteria(bloc, const ExploreCriteriaChanged(keyword: 'lens'));
      expect(bloc.state.categoryId, 'CATEGORY_1');
      expect(bloc.state.brandId, 'OFFLINE_BRAND');
      await criteria(bloc, const ExploreCriteriaChanged(categoryId: null));
      expect(bloc.state.categoryId, isNull);
      expect(bloc.state.keyword, 'lens');
      expect(bloc.state.branchId, 'OFFLINE_BRANCH');
      expect(bloc.state.brandId, 'OFFLINE_BRAND');
      await criteria(
        bloc,
        const ExploreCriteriaChanged(
          brandId: null,
          branchId: null,
          keyword: '',
        ),
      );
      expect(bloc.state.brandId, isNull);
      expect(bloc.state.branchId, isNull);
      expect(bloc.state.keyword, '');
    },
  );

  test(
    'a category change discards an in-flight old page and resets pagination',
    () async {
      final oldPage = Completer<Map<String, dynamic>>();
      final repo =
          ExploreCatalogFake()
            ..reply =
                (i) async =>
                    i == 1
                        ? oldPage.future
                        : {
                          'tongSo': i == 0 ? 30 : 1,
                          'products': [
                            sampleProduct(id: i == 0 ? 'OLD' : 'NEW'),
                          ],
                        };
      final bloc = ExploreBloc(repository: repo);
      addTearDown(bloc.close);
      await criteria(
        bloc,
        const ExploreCriteriaChanged(categoryId: 'CATEGORY_0'),
      );
      final loading = bloc.stream.firstWhere(
        (s) => s.loadMoreStatus == ExploreLoadMoreStatus.loading,
      );
      bloc.add(ExploreLoadMore());
      await loading;
      await criteria(
        bloc,
        const ExploreCriteriaChanged(categoryId: 'CATEGORY_1'),
      );
      oldPage.complete({
        'tongSo': 30,
        'products': [sampleProduct(id: 'STALE_PAGE')],
      });
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.products.map((p) => p.id), ['NEW']);
      expect(bloc.state.currentPage, 1);
      expect(bloc.state.hasMore, isFalse);
      expect(repo.requests.last.category, 'CATEGORY_1');
      expect(repo.requests.last.page, 1);
    },
  );

  test('a failed query retries exactly the same criteria', () async {
    final repo = ExploreCatalogFake()..fail = true;
    final bloc = ExploreBloc(repository: repo);
    addTearDown(bloc.close);
    await criteria(
      bloc,
      const ExploreCriteriaChanged(
        keyword: 'lens',
        categoryId: 'CATEGORY_1',
        branchId: 'OFFLINE_BRANCH',
      ),
    );
    expect(bloc.state.status, ExploreStatus.failure);
    repo.fail = false;
    final done = bloc.stream.firstWhere(
      (s) => s.status == ExploreStatus.success,
    );
    bloc.add(ExploreRetry());
    await done;
    expect(repo.requests.last.keyword, 'lens');
    expect(repo.requests.last.category, 'CATEGORY_1');
    expect(repo.requests.last.branch, 'OFFLINE_BRANCH');
  });
}
