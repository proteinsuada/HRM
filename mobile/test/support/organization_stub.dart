import 'package:hrm_mobile/features/organization/repositories/organization_repository.dart';

class OrganizationStub implements OrganizationRepository {
  final regions = <SalesRegion>[
    const SalesRegion(id: 'south', code: 'SOUTH', name: 'Miền Nam'),
  ];
  final stores = <SalesStore>[
    const SalesStore(
      id: 'q7',
      code: 'Q7',
      name: 'Cửa hàng Quận 7',
      address: 'Quận 7',
      regionId: 'south',
      regionName: 'Miền Nam',
    ),
  ];
  @override
  Future<OrganizationData> load() async =>
      OrganizationData(regions: List.of(regions), stores: List.of(stores));
  @override
  Future<void> createRegion(String code, String name) async {
    regions.add(
      SalesRegion(id: code.toLowerCase(), code: code.toUpperCase(), name: name),
    );
  }

  @override
  Future<void> createStore(
    String code,
    String name,
    String address,
    String? regionId,
  ) async {
    stores.add(
      SalesStore(
        id: code.toLowerCase(),
        code: code.toUpperCase(),
        name: name,
        address: address,
        regionId: regionId,
        regionName: regions.where((r) => r.id == regionId).firstOrNull?.name,
      ),
    );
  }

  @override
  Future<void> assignStore(String storeId, String? regionId) async {
    final index = stores.indexWhere((s) => s.id == storeId);
    final old = stores[index];
    stores[index] = SalesStore(
      id: old.id,
      code: old.code,
      name: old.name,
      address: old.address,
      regionId: regionId,
      regionName: regions.where((r) => r.id == regionId).firstOrNull?.name,
    );
  }
}
