import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../auth/data/auth_models.dart';
import '../data/finance_models.dart';
import '../data/finance_repository.dart';
import 'finance_widgets.dart';

class FlatDirectoryPage extends StatefulWidget {
  const FlatDirectoryPage({
    super.key,
    required this.repository,
    required this.societyId,
    required this.role,
    required this.canEditRates,
    required this.onChanged,
  });

  final FinanceRepository repository;
  final String societyId;
  final String role;
  final bool canEditRates;
  final VoidCallback onChanged;

  @override
  State<FlatDirectoryPage> createState() => _FlatDirectoryPageState();
}

enum _UnitDirectoryKind { flats, shops }

class _FlatDirectoryPageState extends State<FlatDirectoryPage> {
  late Future<_FlatDirectoryData> _future;
  Future<_ShopDirectoryData>? _shopsFuture;
  _UnitDirectoryKind _kind = _UnitDirectoryKind.flats;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_FlatDirectoryData> _load() async {
    final flats = await widget.repository.listFlats(
      widget.societyId,
      role: widget.role,
    );
    final config = await widget.repository.getMaintenanceConfig(
      widget.societyId,
      role: widget.role,
    );
    return _FlatDirectoryData(flats: flats, config: config);
  }

  Future<_ShopDirectoryData> _loadShops() async {
    final results = await Future.wait<Object>([
      widget.repository.listShops(widget.societyId, role: widget.role),
      widget.repository.getShopMaintenanceConfig(
        widget.societyId,
        role: widget.role,
      ),
    ]);
    return _ShopDirectoryData(
      shops: results[0] as List<FinanceShop>,
      config: results[1] as ShopMaintenanceConfig,
    );
  }

  void _selectKind(_UnitDirectoryKind kind) {
    setState(() {
      _kind = kind;
      if (kind == _UnitDirectoryKind.shops && _shopsFuture == null) {
        _shopsFuture = _loadShops();
      }
    });
  }

  Future<void> _createOrEditShop([FinanceShop? existing]) async {
    final input = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (context) => _ShopEditorDialog(shop: existing),
    );
    if (input == null || !mounted) return;
    try {
      if (existing == null) {
        await widget.repository.createShop(
          widget.societyId,
          input,
          role: widget.role,
        );
      } else {
        await widget.repository.updateShop(
          widget.societyId,
          existing.id,
          input,
          role: widget.role,
        );
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            existing == null ? 'Shop added.' : 'Shop updated.',
          ),
        ),
      );
      setState(() {
        _shopsFuture = _loadShops();
      });
      widget.onChanged();
    } on ApiException catch (error) {
      if (mounted) _showError(error.message);
    } on FormatException catch (error) {
      if (mounted) _showError(financeFormatError(error));
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<_UnitDirectoryKind>(
              segments: const [
                ButtonSegment(
                  value: _UnitDirectoryKind.flats,
                  icon: Icon(Icons.apartment_outlined),
                  label: Text('Flats'),
                ),
                ButtonSegment(
                  value: _UnitDirectoryKind.shops,
                  icon: Icon(Icons.storefront_outlined),
                  label: Text('Shops'),
                ),
              ],
              selected: {_kind},
              onSelectionChanged: (selection) => _selectKind(selection.first),
            ),
          ),
        ),
        Expanded(
          child: _kind == _UnitDirectoryKind.flats
              ? _buildFlatsView()
              : _buildShopsView(),
        ),
      ],
    );
  }

  Widget _buildFlatsView() => FutureBuilder<_FlatDirectoryData>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const FinanceLoadingState(label: 'Loading flat directory…');
      }
      if (snapshot.hasError) {
        return FinanceErrorState(
          error: snapshot.error!,
          onRetry: () => setState(() => _future = _load()),
        );
      }
      final data = snapshot.data!;
      if (data.flats.isEmpty) {
        return const FinanceEmptyState(
          title: 'No flats found',
          message: 'No flat records are available in this society.',
          icon: Icons.apartment_outlined,
        );
      }
      return RefreshIndicator(
        onRefresh: () async {
          final future = _load();
          setState(() => _future = future);
          await future;
        },
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              '${data.flats.length} flats',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            for (final flat in data.flats)
              _FlatDirectoryCard(
                flat: flat,
                config: data.config,
              ),
          ],
        ),
      );
    },
  );

  Widget _buildShopsView() => FutureBuilder<_ShopDirectoryData>(
    future: _shopsFuture ??= _loadShops(),
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const FinanceLoadingState(label: 'Loading shop directory…');
      }
      if (snapshot.hasError) {
        return FinanceErrorState(
          error: snapshot.error!,
          onRetry: () => setState(() => _shopsFuture = _loadShops()),
        );
      }
      final data = snapshot.data!;
      return RefreshIndicator(
        onRefresh: () async {
          final future = _loadShops();
          setState(() => _shopsFuture = future);
          await future;
        },
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (widget.canEditRates) ...[
              FilledButton.icon(
                onPressed: () => _createOrEditShop(),
                icon: const Icon(Icons.add_business_outlined),
                label: const Text('Add commercial shop'),
              ),
              const SizedBox(height: 12),
            ],
            if (data.shops.isEmpty)
              const FinanceEmptyState(
                title: 'No commercial shops found',
                message: 'Add shops in this society to manage commercial billing.',
                icon: Icons.storefront_outlined,
              )
            else ...[
              Text(
                '${data.shops.length} shops',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              for (final shop in data.shops)
                _ShopDirectoryCard(
                  shop: shop,
                  config: data.config,
                  canEdit: widget.canEditRates,
                  onEdit: () => _createOrEditShop(shop),
                ),
            ],
          ],
        ),
      );
    },
  );
}

class _FlatDirectoryData {
  const _FlatDirectoryData({required this.flats, required this.config});

  final List<FinanceFlat> flats;
  final MaintenanceConfig config;
}

class _ShopDirectoryData {
  const _ShopDirectoryData({required this.shops, required this.config});

  final List<FinanceShop> shops;
  final ShopMaintenanceConfig config;
}

class _FlatDirectoryCard extends StatelessWidget {
  const _FlatDirectoryCard({
    required this.flat,
    required this.config,
  });

  final FinanceFlat flat;
  final MaintenanceConfig config;

  @override
  Widget build(BuildContext context) {
    final area = flat.areaSqFt;
    final method = config.maintenanceMethod?.trim().toLowerCase();
    final maintenance = maintenanceAmountForFlat(flat, config);
    final maintenanceSource = switch (method) {
      'fixed_per_flat' => 'fixed monthly amount',
      'by_bhk' => 'BHK rate',
      _ => 'configured rate',
    };
    final parking = flat.hasParking ? config.parkingPerSlot : 0.0;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 5),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${flat.wing}-${flat.flatNumber}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              [
                if (flat.flatType != null) flat.flatType!,
                if (area != null) '${area.toStringAsFixed(0)} sq.ft.',
                if (flat.floor != null) 'Floor ${flat.floor}',
              ].join(' · '),
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 8),
            Text(
              flat.hasParking
                  ? 'Parking ${flat.parkingNumber} · ${financeMoney(parking)}/month'
                  : 'No parking allocated',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
            if (maintenance != null) ...[
              const SizedBox(height: 4),
              Text(
                'Maintenance preview ${financeMoney(maintenance)}/month'
                ' · $maintenanceSource',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ] else if (method == 'by_bhk') ...[
              const SizedBox(height: 4),
              Text(
                'Maintenance preview unavailable · no matching BHK rate',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

enum _RatesMode { flats, shops }

class MaintenanceConfigurationPage extends StatefulWidget {
  const MaintenanceConfigurationPage({
    super.key,
    required this.repository,
    required this.societyId,
    required this.role,
    required this.onChanged,
  });

  final FinanceRepository repository;
  final String societyId;
  final String role;
  final VoidCallback onChanged;

  @override
  State<MaintenanceConfigurationPage> createState() =>
      _MaintenanceConfigurationPageState();
}

class _MaintenanceConfigurationPageState
    extends State<MaintenanceConfigurationPage> {
  _RatesMode _mode = _RatesMode.flats;
  late Future<MaintenanceConfig> _flatConfigFuture = widget.repository
      .getMaintenanceConfig(widget.societyId, role: widget.role);
  Future<ShopMaintenanceConfig>? _shopConfigFuture;

  void _selectMode(_RatesMode mode) {
    setState(() {
      _mode = mode;
      if (mode == _RatesMode.shops && _shopConfigFuture == null) {
        _shopConfigFuture = widget.repository.getShopMaintenanceConfig(
          widget.societyId,
          role: widget.role,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
        child: SizedBox(
          width: double.infinity,
          child: SegmentedButton<_RatesMode>(
            segments: const [
              ButtonSegment(
                value: _RatesMode.flats,
                icon: Icon(Icons.apartment_outlined),
                label: Text('Residential Flats'),
              ),
              ButtonSegment(
                value: _RatesMode.shops,
                icon: Icon(Icons.storefront_outlined),
                label: Text('Commercial Shops'),
              ),
            ],
            selected: {_mode},
            onSelectionChanged: (selection) => _selectMode(selection.first),
          ),
        ),
      ),
      Expanded(
        child: _mode == _RatesMode.flats
            ? FutureBuilder<MaintenanceConfig>(
                future: _flatConfigFuture,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const FinanceLoadingState(
                      label: 'Loading rate configuration…',
                    );
                  }
                  if (snapshot.hasError) {
                    return FinanceErrorState(
                      error: snapshot.error!,
                      onRetry: () => setState(() {
                        _flatConfigFuture = widget.repository
                            .getMaintenanceConfig(
                              widget.societyId,
                              role: widget.role,
                            );
                      }),
                    );
                  }
                  return _MaintenanceConfigurationForm(
                    key: ValueKey(snapshot.data),
                    repository: widget.repository,
                    societyId: widget.societyId,
                    role: widget.role,
                    config: snapshot.data!,
                    onChanged: widget.onChanged,
                  );
                },
              )
            : FutureBuilder<ShopMaintenanceConfig>(
                future: _shopConfigFuture ??= widget.repository
                    .getShopMaintenanceConfig(
                      widget.societyId,
                      role: widget.role,
                    ),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const FinanceLoadingState(
                      label: 'Loading shop rate configuration…',
                    );
                  }
                  if (snapshot.hasError) {
                    return FinanceErrorState(
                      error: snapshot.error!,
                      onRetry: () => setState(() {
                        _shopConfigFuture = widget.repository
                            .getShopMaintenanceConfig(
                              widget.societyId,
                              role: widget.role,
                            );
                      }),
                    );
                  }
                  return _ShopMaintenanceConfigurationForm(
                    key: ValueKey(snapshot.data),
                    repository: widget.repository,
                    societyId: widget.societyId,
                    role: widget.role,
                    config: snapshot.data!,
                    onChanged: () {
                      setState(() {
                        _shopConfigFuture = widget.repository
                            .getShopMaintenanceConfig(
                              widget.societyId,
                              role: widget.role,
                            );
                      });
                      widget.onChanged();
                    },
                  );
                },
              ),
      ),
    ],
  );
}

class _MaintenanceConfigurationForm extends StatefulWidget {
  const _MaintenanceConfigurationForm({
    super.key,
    required this.repository,
    required this.societyId,
    required this.role,
    required this.config,
    required this.onChanged,
  });

  final FinanceRepository repository;
  final String societyId;
  final String role;
  final MaintenanceConfig config;
  final VoidCallback onChanged;

  @override
  State<_MaintenanceConfigurationForm> createState() =>
      _MaintenanceConfigurationFormState();
}

class _BhkRowControllers {
  _BhkRowControllers({String bhkType = '', String amount = ''})
    : bhkType = TextEditingController(text: bhkType),
      amount = TextEditingController(text: amount);

  final TextEditingController bhkType;
  final TextEditingController amount;

  void dispose() {
    bhkType.dispose();
    amount.dispose();
  }
}

class _MaintenanceConfigurationFormState
    extends State<_MaintenanceConfigurationForm> {
  final _formKey = GlobalKey<FormState>();
  late String _method = widget.config.maintenanceMethod == 'by_bhk' ||
          (widget.config.maintenanceMethod == null &&
              widget.config.bhkRates.isNotEmpty)
      ? 'by_bhk'
      : 'fixed_per_flat';
  late final TextEditingController _fixedMonthlyAmount = TextEditingController(
    text: widget.config.fixedMonthlyAmount?.toString() ?? '',
  );
  late final List<_BhkRowControllers> _bhkRows = widget.config.bhkRates.isNotEmpty
      ? widget.config.bhkRates
            .map(
              (rate) => _BhkRowControllers(
                bhkType: rate.bhkType,
                amount: rate.amount.toString(),
              ),
            )
            .toList()
      : [
          _BhkRowControllers(bhkType: '1BHK'),
          _BhkRowControllers(bhkType: '2BHK'),
        ];
  late final TextEditingController _parkingPerSlot = TextEditingController(
    text: widget.config.parkingPerSlot.toString(),
  );
  late final TextEditingController _dueDay = TextEditingController(
    text: widget.config.dueDay.toString(),
  );
  bool _saving = false;

  @override
  void dispose() {
    _fixedMonthlyAmount.dispose();
    for (final row in _bhkRows) {
      row.dispose();
    }
    _parkingPerSlot.dispose();
    _dueDay.dispose();
    super.dispose();
  }

  String? _validatePositiveAmount(String? value) {
    final parsed = double.tryParse(value?.trim() ?? '');
    if (parsed == null || !parsed.isFinite || parsed <= 0 || parsed > 1000000) {
      return 'Enter a value > 0 up to 1,000,000';
    }
    return null;
  }

  String? _validateNonNegativeRate(String? value) {
    final parsed = double.tryParse(value?.trim() ?? '');
    if (parsed == null || !parsed.isFinite || parsed < 0 || parsed > 1000000) {
      return 'Enter a value from 0 to 1,000,000';
    }
    return null;
  }

  String? _validateBhkType(int index, String? value) {
    final normalized = (value ?? '').trim().toUpperCase();
    if (!RegExp(r'^[1-9][0-9]*BHK$').hasMatch(normalized)) {
      return 'Use format like 2BHK';
    }
    for (var i = 0; i < _bhkRows.length; i++) {
      if (i != index &&
          _bhkRows[i].bhkType.text.trim().toUpperCase() == normalized) {
        return 'Duplicate BHK';
      }
    }
    return null;
  }

  String? _validateDueDay(String? value) {
    final parsed = int.tryParse(value?.trim() ?? '');
    if (parsed == null || parsed < 1 || parsed > 28) {
      return 'Use a day from 1 to 28';
    }
    return null;
  }

  void _addBhkRow() {
    setState(() {
      _bhkRows.add(_BhkRowControllers(bhkType: '${_bhkRows.length + 1}BHK'));
    });
  }

  void _removeBhkRow(int index) {
    if (_bhkRows.length <= 1) return;
    setState(() {
      _bhkRows.removeAt(index).dispose();
    });
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    try {
      final updates = <String, Object>{
        'maintenanceMethod': _method,
        if (_method == 'fixed_per_flat')
          'fixedMonthlyAmount': double.parse(_fixedMonthlyAmount.text.trim())
        else
          'bhkRates': [
            for (final row in _bhkRows)
              {
                'bhkType': row.bhkType.text.trim().toUpperCase(),
                'amount': double.parse(row.amount.text.trim()),
              },
          ],
        'parkingPerSlot': double.parse(_parkingPerSlot.text.trim()),
        'dueDay': int.parse(_dueDay.text.trim()),
      };
      await widget.repository.updateMaintenanceConfig(
        widget.societyId,
        updates,
        role: widget.role,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Society rates saved.')));
      widget.onChanged();
    } on ApiException catch (error) {
      if (mounted) _showError(error.message);
    } on FormatException catch (error) {
      if (mounted) _showError(financeFormatError(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _formKey,
    child: ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
      children: [
        Text(
          'Society maintenance rates',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        Text(
          'Choose fixed or BHK-based monthly residential maintenance plus optional parking charges per slot. Generated bills keep a fixed calculation snapshot.',
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<String>(
            segments: const [
              ButtonSegment(
                value: 'fixed_per_flat',
                label: Text('Fixed per flat'),
              ),
              ButtonSegment(
                value: 'by_bhk',
                label: Text('By BHK'),
              ),
            ],
            selected: {_method},
            onSelectionChanged: (selection) =>
                setState(() => _method = selection.first),
          ),
        ),
        const SizedBox(height: 16),
        if (_method == 'fixed_per_flat')
          _RateField(
            controller: _fixedMonthlyAmount,
            label: 'Fixed monthly maintenance per flat',
            validator: _validatePositiveAmount,
          )
        else ...[
          for (var i = 0; i < _bhkRows.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 2,
                    child: TextFormField(
                      controller: _bhkRows[i].bhkType,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(labelText: 'BHK type'),
                      validator: (value) => _validateBhkType(i, value),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 3,
                    child: TextFormField(
                      controller: _bhkRows[i].amount,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp(r'^\d*\.?\d{0,2}'),
                        ),
                      ],
                      decoration: const InputDecoration(
                        labelText: 'Monthly amount',
                        prefixText: '₹ ',
                      ),
                      validator: _validatePositiveAmount,
                    ),
                  ),
                  if (_bhkRows.length > 1)
                    IconButton(
                      onPressed: _saving ? null : () => _removeBhkRow(i),
                      icon: const Icon(Icons.delete_outline),
                      tooltip: 'Remove BHK tier',
                    ),
                ],
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _saving ? null : _addBhkRow,
              icon: const Icon(Icons.add),
              label: const Text('Add BHK tier'),
            ),
          ),
          const SizedBox(height: 8),
        ],
        _RateField(
          controller: _parkingPerSlot,
          label: 'Monthly parking per slot',
          validator: _validateNonNegativeRate,
        ),
        _RateField(
          controller: _dueDay,
          label: 'Monthly due day (1–28)',
          validator: _validateDueDay,
          decimal: false,
        ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Save changes'),
        ),
        const SizedBox(height: 10),
        OutlinedButton(
          onPressed: _saving ? null : widget.onChanged,
          child: const Text('Cancel changes'),
        ),
      ],
    ),
  );
}

class _RateField extends StatelessWidget {
  const _RateField({
    required this.controller,
    required this.label,
    required this.validator,
    this.decimal = true,
  });

  final TextEditingController controller;
  final String label;
  final String? Function(String?) validator;
  final bool decimal;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: controller,
      keyboardType: TextInputType.numberWithOptions(decimal: decimal),
      inputFormatters: [
        FilteringTextInputFormatter.allow(
          decimal ? RegExp(r'^\d*\.?\d{0,2}') : RegExp(r'^\d{0,2}'),
        ),
      ],
      decoration: InputDecoration(
        labelText: label,
        prefixText: decimal ? '₹ ' : null,
      ),
      validator: validator,
    ),
  );
}

class AccountPage extends StatelessWidget {
  const AccountPage({
    super.key,
    required this.membership,
    required this.user,
    required this.onSignOut,
  });

  final SocietyMembership membership;
  final AuthUser user;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      CircleAvatar(
        radius: 32,
        backgroundColor: AppColors.blueSoft,
        child: Text(
          user.fullName.isEmpty ? '?' : user.fullName[0].toUpperCase(),
          style: Theme.of(
            context,
          ).textTheme.headlineSmall?.copyWith(color: AppColors.blue),
        ),
      ),
      const SizedBox(height: 14),
      Text(
        user.fullName,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.titleLarge,
      ),
      Text(
        user.email ?? 'Email not provided',
        textAlign: TextAlign.center,
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary),
      ),
      const SizedBox(height: 24),
      _ProfileLine(label: 'Society', value: membership.societyName),
      _ProfileLine(label: 'Role', value: membership.role),
      if (membership.flatNumber != null)
        _ProfileLine(
          label: 'Flat',
          value: '${membership.wing ?? ''}-${membership.flatNumber}',
        ),
      const SizedBox(height: 24),
      OutlinedButton.icon(
        onPressed: onSignOut,
        icon: const Icon(Icons.logout_outlined),
        label: const Text('Sign out'),
      ),
    ],
  );
}

class _ProfileLine extends StatelessWidget {
  const _ProfileLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(label, style: Theme.of(context).textTheme.bodySmall),
    subtitle: Text(value, style: Theme.of(context).textTheme.bodyLarge),
  );
}

class _ShopDirectoryCard extends StatelessWidget {
  const _ShopDirectoryCard({
    required this.shop,
    required this.config,
    required this.canEdit,
    required this.onEdit,
  });

  final FinanceShop shop;
  final ShopMaintenanceConfig config;
  final bool canEdit;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 5),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.storefront_outlined,
                  color: AppColors.navy,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    shop.displayLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: shop.isActive
                        ? AppColors.successSoft
                        : AppColors.border,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    shop.isActive ? 'Active' : 'Inactive',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: shop.isActive
                          ? AppColors.success
                          : AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              shop.isActive && config.fixedMonthlyAmount != null
                  ? 'Monthly shop maintenance: ${financeMoney(config.fixedMonthlyAmount!)}'
                  : shop.isActive
                  ? 'Shop monthly maintenance amount not set yet.'
                  : 'Inactive shop — excluded from billing.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            if (canEdit) ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Edit shop'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ShopEditorDialog extends StatefulWidget {
  const _ShopEditorDialog({this.shop});

  final FinanceShop? shop;

  @override
  State<_ShopEditorDialog> createState() => _ShopEditorDialogState();
}

class _ShopEditorDialogState extends State<_ShopEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _shopNumber = TextEditingController(
    text: widget.shop?.shopNumber ?? '',
  );
  late final TextEditingController _shopName = TextEditingController(
    text: widget.shop?.shopName ?? '',
  );
  late bool _isActive = widget.shop?.isActive ?? true;

  @override
  void dispose() {
    _shopNumber.dispose();
    _shopName.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.shop == null ? 'Add commercial shop' : 'Edit shop'),
    content: Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            controller: _shopNumber,
            decoration: const InputDecoration(labelText: 'Shop number *'),
            validator: (value) {
              if ((value ?? '').trim().isEmpty) {
                return 'Shop number is required';
              }
              return null;
            },
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _shopName,
            decoration: const InputDecoration(labelText: 'Shop name *'),
            validator: (value) {
              if ((value ?? '').trim().isEmpty) {
                return 'Shop name is required';
              }
              return null;
            },
          ),
          const SizedBox(height: 10),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Active for billing'),
            value: _isActive,
            onChanged: (value) => setState(() => _isActive = value),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (!(_formKey.currentState?.validate() ?? false)) return;
          Navigator.pop<Map<String, Object?>>(context, {
            'shopNumber': _shopNumber.text.trim(),
            'shopName': _shopName.text.trim(),
            'isActive': _isActive,
          });
        },
        child: Text(widget.shop == null ? 'Add shop' : 'Save shop'),
      ),
    ],
  );
}

class _ShopMaintenanceConfigurationForm extends StatefulWidget {
  const _ShopMaintenanceConfigurationForm({
    super.key,
    required this.repository,
    required this.societyId,
    required this.role,
    required this.config,
    required this.onChanged,
  });

  final FinanceRepository repository;
  final String societyId;
  final String role;
  final ShopMaintenanceConfig config;
  final VoidCallback onChanged;

  @override
  State<_ShopMaintenanceConfigurationForm> createState() =>
      _ShopMaintenanceConfigurationFormState();
}

class _ShopMaintenanceConfigurationFormState
    extends State<_ShopMaintenanceConfigurationForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _fixedAmount = TextEditingController(
    text: widget.config.fixedMonthlyAmount?.toString() ?? '',
  );
  late final TextEditingController _dueDay = TextEditingController(
    text: widget.config.dueDay.toString(),
  );
  late final TextEditingController _interestRate = TextEditingController(
    text: widget.config.interestRate?.toString() ?? '0',
  );
  late final TextEditingController _graceDays = TextEditingController(
    text: widget.config.gracePeriodDays?.toString() ?? '0',
  );
  bool _saving = false;

  @override
  void dispose() {
    _fixedAmount.dispose();
    _dueDay.dispose();
    _interestRate.dispose();
    _graceDays.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    try {
      await widget.repository.updateShopMaintenanceConfig(
        widget.societyId,
        {
          'fixedMonthlyAmount': double.parse(_fixedAmount.text.trim()),
          'paymentCycle': 'monthly',
          'dueDay': int.parse(_dueDay.text.trim()),
          'interestRate': double.parse(_interestRate.text.trim()),
          'gracePeriodDays': int.parse(_graceDays.text.trim()),
        },
        role: widget.role,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Shop maintenance settings saved.')),
      );
      widget.onChanged();
    } on ApiException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    } on FormatException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(financeFormatError(error))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _formKey,
    child: ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
      children: [
        Text(
          'Commercial shop maintenance',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        Text(
          'Applied as an equal fixed monthly charge to every active shop, completely independent from residential flat billing.',
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.blueSoft,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Text(
            'Interest calculation is disabled. Interest rate and grace period are stored for configuration only and are not added to shop bills.',
            style: TextStyle(color: AppColors.navy, fontSize: 13),
          ),
        ),
        const SizedBox(height: 18),
        _RateField(
          controller: _fixedAmount,
          label: 'Fixed monthly amount per shop',
          validator: (value) {
            final parsed = double.tryParse(value?.trim() ?? '');
            if (parsed == null || parsed <= 0 || parsed > 1000000) {
              return 'Enter a positive amount up to 1,000,000';
            }
            return null;
          },
        ),
        _RateField(
          controller: _dueDay,
          label: 'Shop due day (1–28)',
          decimal: false,
          validator: (value) {
            final parsed = int.tryParse(value?.trim() ?? '');
            if (parsed == null || parsed < 1 || parsed > 28) {
              return 'Use a day from 1 to 28';
            }
            return null;
          },
        ),
        _RateField(
          controller: _interestRate,
          label: 'Stored interest rate % (calculation disabled)',
          validator: (value) {
            final parsed = double.tryParse(value?.trim() ?? '');
            if (parsed == null || parsed < 0 || parsed > 100) {
              return 'Enter a rate from 0 to 100';
            }
            return null;
          },
        ),
        _RateField(
          controller: _graceDays,
          label: 'Stored grace period days',
          decimal: false,
          validator: (value) {
            final parsed = int.tryParse(value?.trim() ?? '');
            if (parsed == null || parsed < 0 || parsed > 60) {
              return 'Use 0 to 60 days';
            }
            return null;
          },
        ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Save shop configuration'),
        ),
      ],
    ),
  );
}
