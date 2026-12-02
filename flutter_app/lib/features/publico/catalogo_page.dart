import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/ui.dart';

class CatalogoPage extends StatefulWidget {
  const CatalogoPage({super.key});

  @override
  State<CatalogoPage> createState() => _CatalogoPageState();
}

class _CatalogoPageState extends State<CatalogoPage> {
  late Future<List<Json>> _futuro = Api.i.lista('/api/publico/examenes');
  String _filtro = '';
  String _categoria = '';
  bool _soloAyuno = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/'),
        ),
        title: const Text('Catálogo de exámenes'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.only(left: 16, top: 8),
                child: MigasPan(
                  items: [('Inicio', '/'), ('Catálogo de exámenes', null)],
                ),
              ),
              Expanded(
                child: Cargador<List<Json>>(
                  future: _futuro,
                  onReintentar: () => setState(
                    () => _futuro = Api.i.lista('/api/publico/examenes'),
                  ),
                  esVacio: (lista) => lista.isEmpty,
                  vacio: 'No hay exámenes disponibles.',
                  builder: (c, lista) {
                    final categorias =
                        lista
                            .map((e) => '${e['categoria'] ?? ''}')
                            .where((categoria) => categoria.isNotEmpty)
                            .toSet()
                            .toList()
                          ..sort();
                    final xs = lista
                        .where(
                          (e) =>
                              '${e['nombre']} ${e['categoria']} ${e['codigo']}'
                                  .toLowerCase()
                                  .contains(_filtro.trim().toLowerCase()) &&
                              (_categoria.isEmpty ||
                                  e['categoria'] == _categoria) &&
                              (!_soloAyuno || e['requiere_ayuno'] == true),
                        )
                        .toList();
                    return Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            children: [
                              CampoBusqueda(
                                valor: _filtro,
                                hintText: 'Buscar examen, categoría o código',
                                onChanged: (v) => setState(() => _filtro = v),
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 12,
                                runSpacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  SizedBox(
                                    width: 280,
                                    child: DropdownButtonFormField<String>(
                                      initialValue: _categoria,
                                      isExpanded: true,
                                      decoration: const InputDecoration(
                                        labelText: 'Categoría',
                                        prefixIcon: Icon(Icons.filter_list),
                                      ),
                                      items: [
                                        const DropdownMenuItem(
                                          value: '',
                                          child: Text('Todas las categorías'),
                                        ),
                                        for (final categoria in categorias)
                                          DropdownMenuItem(
                                            value: categoria,
                                            child: Text(
                                              categoria,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                      ],
                                      onChanged: (v) =>
                                          setState(() => _categoria = v ?? ''),
                                    ),
                                  ),
                                  FilterChip(
                                    label: const Text('Requiere ayuno'),
                                    selected: _soloAyuno,
                                    onSelected: (v) =>
                                        setState(() => _soloAyuno = v),
                                  ),
                                  TextButton.icon(
                                    onPressed: () => setState(() {
                                      _filtro = '';
                                      _categoria = '';
                                      _soloAyuno = false;
                                    }),
                                    icon: const Icon(Icons.clear_all),
                                    label: const Text('Limpiar filtros'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: xs.isEmpty
                              ? const Center(
                                  child: Text(
                                    'No se encontraron exámenes con esos filtros.',
                                    textAlign: TextAlign.center,
                                  ),
                                )
                              : ListView.separated(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                  ),
                                  itemCount: xs.length,
                                  separatorBuilder: (_, _) =>
                                      const Divider(height: 1),
                                  itemBuilder: (c, i) {
                                    final e = xs[i];
                                    return FichaClinica(
                                      leading: CircleAvatar(
                                        child: Text(
                                          '${e['categoria']}'.substring(0, 1),
                                        ),
                                      ),
                                      title: Text('${e['nombre']}'),
                                      subtitle: Text(
                                        '${e['categoria']} · Muestra: ${e['tipo_muestra']}'
                                        '${e['requiere_ayuno'] == true ? ' · Requiere ayuno' : ''} · Entrega ${e['tiempo_entrega_horas']} h',
                                      ),
                                      trailing: Text(
                                        dinero(e['precio']),
                                        style: Theme.of(c)
                                            .textTheme
                                            .titleMedium,
                                      ),
                                      onTap: () =>
                                          context.go('/catalogo/${e['id']}'),
                                    );
                                  },
                                ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ExamenDetallePage extends StatelessWidget {
  const ExamenDetallePage({super.key, required this.id});
  final int id;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/catalogo'),
        ),
        title: const Text('Detalle del examen'),
      ),
      body: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: MigasPan(
              items: [
                ('Inicio', '/'),
                ('Catálogo de exámenes', '/catalogo'),
                ('Detalle del examen', null),
              ],
            ),
          ),
          Expanded(
            child: Cargador<Json>(
              future: Api.i
                  .get<Map>('/api/publico/examenes/$id')
                  .then((m) => m.cast<String, dynamic>()),
              builder: (c, e) => ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 900),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            '${e['nombre']}',
                            style: Theme.of(c).textTheme.headlineSmall,
                          ),
                          const SizedBox(height: 16),
                          Seccion(
                            titulo: 'Información',
                            child: Column(
                              children: [
                                Dato('Código', '${e['codigo']}'),
                                Dato('Categoría', '${e['categoria']}'),
                                Dato('Precio', dinero(e['precio'])),
                                Dato('Tipo de muestra', '${e['tipo_muestra']}'),
                                Dato(
                                  'Ayuno',
                                  e['requiere_ayuno'] == true ? 'Sí' : 'No',
                                ),
                                Dato(
                                  'Preparación',
                                  '${e['preparacion'] ?? 'Ninguna'}',
                                ),
                                Dato(
                                  'Entrega',
                                  '${e['tiempo_entrega_horas']} horas',
                                ),
                              ],
                            ),
                          ),
                          if (e['parametros'] is List)
                            Seccion(
                              titulo: 'Parámetros y valores de referencia',
                              child: Column(
                                children: [
                                  for (final p
                                      in (e['parametros'] as List).cast<Map>())
                                    Dato(
                                      '${p['nombre']}',
                                      p['valor_min'] != null ||
                                              p['valor_max'] != null
                                          ? '${num4(p['valor_min'])} – ${num4(p['valor_max'])} ${p['unidad'] ?? ''}'
                                          : '${p['referencia_texto']}',
                                    ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
