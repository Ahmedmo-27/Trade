import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:image_picker/image_picker.dart';

import 'item_details.dart';
import 'listing.dart';
import 'listing_detail_screen.dart';
import 'proposals/proposal_widgets.dart';

const _maxPhotos = 5;

typedef PickPhotos = Future<List<Uint8List>> Function({required bool camera});

/// Resizing keeps a phone photo well under the Worker's 5 MB limit.
Future<List<Uint8List>> pickPhotos({required bool camera}) async {
  const size = 1600.0;
  const quality = 80;
  final picker = ImagePicker();
  final List<XFile> files;
  if (camera) {
    final file = await picker.pickImage(
        source: ImageSource.camera,
        maxWidth: size,
        maxHeight: size,
        imageQuality: quality);
    files = [if (file != null) file];
  } else {
    files = await picker.pickMultiImage(
        maxWidth: size, maxHeight: size, imageQuality: quality);
  }
  return [for (final file in files) await file.readAsBytes()];
}

const _steps = [
  ('Photos', Icons.photo_camera_outlined),
  ('Item', Icons.category_outlined),
  ('Condition', Icons.star_outline),
  ('Details', Icons.notes),
  ('Wanted', Icons.swap_horiz),
  ('Review', Icons.visibility_outlined),
];

class ListingFormScreen extends StatefulWidget {
  const ListingFormScreen({
    super.key,
    required this.onSave,
    required this.onUpload,
    this.onSaveDraft,
    this.listing,
    this.area = '',
    this.areas = const [],
    this.pick = pickPhotos,
  });

  /// The listing or draft being edited, or null for a new one.
  final Listing? listing;

  /// The area to start a new listing with.
  final String area;

  /// Places to suggest, from the profile and other listings.
  final List<String> areas;

  final Future<void> Function(ListingDraft draft) onSave;

  /// Keeps an unfinished listing on this phone. Null hides the button.
  final Future<void> Function(Listing draft)? onSaveDraft;

  /// Stores one photo and returns its key.
  final Future<String> Function(Uint8List bytes) onUpload;

  final PickPhotos pick;

  @override
  State<ListingFormScreen> createState() => _ListingFormScreenState();
}

class _ListingFormScreenState extends State<ListingFormScreen> {
  /// One form for each step, so a step is checked before moving on.
  final forms = [for (final _ in _steps) GlobalKey<FormState>()];
  int step = 0;
  final photoField = GlobalKey<FormFieldState<int>>();
  late final details = widget.listing?.details ?? const ItemDetails();
  late String have = widget.listing?.have ?? '';
  late String? category = details.category;
  late ItemCondition? condition = details.condition;
  late String description = details.description ?? '';
  late final photos = [...details.photos];
  late String area = details.area ?? widget.area;
  late String destination = details.destination ?? '';
  late bool? hasFaults = details.faults?.isNotEmpty;
  late String faults = details.faults ?? '';
  late final specs = {...details.specs};
  late final included = {...details.included};
  late String? wantCategory = widget.listing?.wantCategory;
  // An older listing has only the text, which is the closest thing to a model.
  late String wantItem = widget.listing?.wantItem ??
      (wantCategory == null ? widget.listing?.want ?? '' : '');
  late ItemCondition? minCondition = widget.listing?.minCondition;
  bool saving = false;
  bool uploading = false;
  String? error;

  /// The category pickers showing every option again after a choice.
  final reopened = <String>{};

  /// The main category open in each picker, while choosing its subcategory.
  final openGroups = <String, String>{};

  bool get isLast => step == _steps.length - 1;
  bool get busy => saving || uploading;

  Future<void> addPhotos({required bool camera}) async {
    if (busy) return;
    setState(() {
      uploading = true;
      error = null;
    });
    try {
      final picked = await widget.pick(camera: camera);
      final room = _maxPhotos - photos.length;
      for (final bytes in picked.take(room)) {
        final key = await widget.onUpload(bytes);
        if (!mounted) return;
        setState(() => photos.add(key));
        photoField.currentState?.didChange(photos.length);
      }
      if (picked.length > room) {
        error =
            'A listing can have $_maxPhotos photos. The rest were left out.';
      }
    } on PlatformException {
      error = camera
          ? 'Could not open the camera. Choose from the gallery instead.'
          : 'Could not open the gallery. Take a photo instead.';
    } catch (_) {
      error = 'Could not add the photo. Check your connection and try again.';
    } finally {
      if (mounted) setState(() => uploading = false);
    }
  }

  /// Moves to [target], or stops at the first step with something missing.
  void goTo(int target) {
    if (busy) return;
    FocusScope.of(context).unfocus();
    for (var i = step; i < target; i++) {
      final invalid = forms[i].currentState!.validateGranularly();
      if (invalid.isEmpty) continue;
      setState(() {
        step = i;
        error = 'Check the highlighted fields.';
      });
      double top(FormFieldState<Object?> field) =>
          (field.context.findRenderObject()! as RenderBox)
              .localToGlobal(Offset.zero)
              .dy;
      final first = invalid.reduce((a, b) => top(a) <= top(b) ? a : b);
      Scrollable.ensureVisible(first.context,
          alignment: 0.1, duration: const Duration(milliseconds: 250));
      return;
    }
    setState(() {
      step = target;
      error = null;
    });
  }

  /// Complete once [goTo] has reached the review.
  ListingDraft draft() => ListingDraft(
        have: have,
        details: ItemDetails(
          category: category,
          condition: condition,
          description: description,
          photos: [...photos],
          area: area,
          destination: destination.isEmpty ? null : destination,
          faults: hasFaults! ? faults : '',
          // Answers to another category's questions stay out.
          specs: {
            for (final spec in itemCategories[category]!.specs)
              if (specs[spec.label] case final value? when value.isNotEmpty)
                spec.label: value,
          },
          included: [
            for (final extra in extras)
              if (included.contains(extra)) extra,
          ],
        ),
        wantCategory: wantCategory!,
        wantItem: wantItem.isEmpty ? null : wantItem,
        minCondition: minCondition,
      );

  /// Whatever is filled in so far, without checking it.
  Listing unfinished() => Listing(
        widget.listing?.id ?? '${DateTime.now().microsecondsSinceEpoch}',
        widget.listing?.owner ?? '',
        have,
        '',
        1,
        'draft',
        details: ItemDetails(
          category: category,
          condition: condition,
          description: description,
          photos: [...photos],
          area: area,
          destination: destination.isEmpty ? null : destination,
          // Empty means no faults, so an undescribed fault stays unanswered.
          faults: switch (hasFaults) {
            false => '',
            true when faults.isNotEmpty => faults,
            _ => null,
          },
          specs: {...specs},
          included: [...included],
        ),
        wantCategory: wantCategory,
        wantItem: wantItem.isEmpty ? null : wantItem,
        minCondition: minCondition,
      );

  Future<void> saveDraft() async {
    if (busy) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.onSaveDraft!(unfinished());
      if (mounted) Navigator.pop(context, false);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        saving = false;
        error = 'Could not save the draft on this phone. Try again.';
      });
    }
  }

  Iterable<String> get extras => itemExtras.where((extra) =>
      extra != 'Charger' || (itemCategories[category]?.powered ?? true));

  Future<void> submit() async {
    // The flag is set before any await, so a second tap does nothing.
    if (busy) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.onSave(draft());
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        saving = false;
        error = 'Could not confirm the save. Check your connection, '
            'and My listings, before trying again.';
      });
    }
  }

  String? validateWantItem(String? _) {
    // "Any other item" would match everything that has no category of its own.
    if (wantItem.isEmpty) {
      return wantCategory == 'Other' ? 'Enter the item you want' : null;
    }
    return itemKey(have) == itemKey(wantItem)
        ? 'Choose a different item'
        : null;
  }

  /// A labelled group of choices that shows its error like a text field.
  Widget choice<T>({
    Key? key,
    required String label,
    required T? value,
    required Widget Function(ValueChanged<T?> select) builder,
    String? Function(T? value)? validator,
  }) =>
      FormField<T>(
        key: key,
        initialValue: value,
        validator: validator,
        builder: (field) {
          final theme = Theme.of(context);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Text(label, style: theme.textTheme.titleMedium),
              builder(field.didChange),
              if (field.errorText case final message?)
                Text(message,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.error)),
            ],
          );
        },
      );

  Widget categoryField(
    String label,
    String? value,
    ValueChanged<String?> onChanged,
  ) =>
      choice<String>(
        key: ValueKey(label),
        label: label,
        value: value,
        validator: (value) => value == null ? 'Choose a category' : null,
        builder: (select) {
          if (value != null && !reopened.contains(label)) {
            final colors = Theme.of(context).colorScheme;
            return ListTile(
              tileColor: colors.primaryContainer,
              textColor: colors.onPrimaryContainer,
              iconColor: colors.onPrimaryContainer,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              leading: Icon(categoryIcon(value)),
              title: Text(value),
              trailing: TextButton(
                onPressed:
                    busy ? null : () => setState(() => reopened.add(label)),
                child: const Text('Change'),
              ),
            );
          }
          final group = openGroups[label];
          if (group == null) {
            return tiles(3, [
              for (final MapEntry(key: name, value: icon) in itemGroups.entries)
                choiceTile(
                  icon: icon,
                  label: name,
                  selected: itemCategories[value]?.group == name,
                  onTap: () => setState(() => openGroups[label] = name),
                ),
            ]);
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextButton.icon(
                onPressed: busy
                    ? null
                    : () => setState(() => openGroups.remove(label)),
                icon: const Icon(Icons.arrow_back),
                label: Text(group),
              ),
              tiles(3, [
                for (final MapEntry(key: name, value: item)
                    in itemCategories.entries)
                  if (item.group == group)
                    choiceTile(
                      icon: item.icon,
                      label: name,
                      selected: value == name,
                      onTap: () {
                        select(name);
                        reopened.remove(label);
                        openGroups.remove(label);
                        onChanged(name);
                      },
                    ),
              ]),
            ],
          );
        },
      );

  /// Equal columns, with one fewer when large text needs the room.
  Widget tiles(int columns, List<Widget> children) => LayoutBuilder(
        builder: (context, constraints) {
          final large = MediaQuery.textScalerOf(context).scale(10) > 13;
          final count = large ? columns - 1 : columns;
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final child in children)
                SizedBox(
                  width: (constraints.maxWidth - 8 * (count - 1)) / count,
                  child: child,
                ),
            ],
          );
        },
      );

  Widget choiceTile({
    required IconData icon,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final colors = Theme.of(context).colorScheme;
    final color = selected ? colors.onPrimaryContainer : colors.onSurface;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color:
            selected ? colors.primaryContainer : colors.surfaceContainerLowest,
        shape: outline(selected),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: busy ? null : onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 96),
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 8,
                children: [
                  Icon(icon, color: selected ? color : colors.primary),
                  Text(label,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: color)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  ShapeBorder outline(bool selected) {
    final colors = Theme.of(context).colorScheme;
    return RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(
        color: selected ? colors.primary : colors.outlineVariant,
        width: selected ? 2 : 1,
      ),
    );
  }

  Widget textField({
    Key? key,
    required String label,
    required String value,
    required ValueChanged<String> onChanged,
    String? hint,
    String? helper,
    int maxLength = 80,
    int minLines = 1,
    bool counter = true,
    TextEditingController? controller,
    FocusNode? focusNode,
    FormFieldValidator<String>? validator,
  }) =>
      TextFormField(
        // Fields come and go above others, and must not swap their text.
        key: key ?? ValueKey(label),
        enabled: !saving,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          helperText: helper,
          helperMaxLines: 2,
          alignLabelWithHint: minLines > 1,
          counterText: counter ? null : '',
        ),
        textCapitalization: TextCapitalization.sentences,
        minLines: minLines,
        maxLines: minLines > 1 ? 8 : 1,
        maxLength: maxLength,
        controller: controller,
        focusNode: focusNode,
        initialValue: controller == null ? value : null,
        onChanged: (value) => onChanged(value.trim()),
        validator: validator,
      );

  /// A text field that suggests the places other listings use.
  Widget placeField({
    required String label,
    required String helper,
    required String value,
    required ValueChanged<String> onChanged,
    required FormFieldValidator<String> validator,
  }) =>
      Autocomplete<String>(
        initialValue: TextEditingValue(text: value),
        optionsViewOpenDirection: OptionsViewOpenDirection.mostSpace,
        optionsBuilder: (text) => widget.areas
            .where((area) => itemKey(area).contains(itemKey(text.text))),
        // Choosing a suggestion does not call the field's onChanged.
        onSelected: onChanged,
        fieldViewBuilder: (_, controller, focusNode, __) => textField(
          label: label,
          hint: 'Nasr City',
          helper: helper,
          value: value,
          maxLength: 60,
          counter: false,
          controller: controller,
          focusNode: focusNode,
          onChanged: onChanged,
          validator: validator,
        ),
      );

  Widget photoPicker() {
    final colors = Theme.of(context).colorScheme;
    final canAdd = !busy && photos.length < _maxPhotos;
    return choice<int>(
      key: photoField,
      label: '${photos.length} of $_maxPhotos photos',
      value: photos.length,
      validator: (_) => photos.isEmpty ? 'Add at least one photo' : null,
      builder: (select) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (photos.isEmpty)
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.primaryContainer,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 56),
                child: Column(
                  spacing: 8,
                  children: [
                    Icon(Icons.add_a_photo_outlined,
                        size: 40, color: colors.onPrimaryContainer),
                    Text('Show every side, and any marks up close',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: colors.onPrimaryContainer)),
                  ],
                ),
              ),
            )
          else ...[
            photoTile(0, 220),
            if (photos.length > 1)
              tiles(3, [
                for (var i = 1; i < photos.length; i++) photoTile(i, 104),
              ]),
            if (photos.length > 1)
              const Text('Tap a photo to make it the cover.'),
          ],
          if (uploading) const LinearProgressIndicator(),
          tiles(2, [
            FilledButton.icon(
              onPressed: canAdd ? () => addPhotos(camera: true) : null,
              icon: const Icon(Icons.photo_camera_outlined),
              label: const Text('Take photo'),
            ),
            OutlinedButton.icon(
              onPressed: canAdd ? () => addPhotos(camera: false) : null,
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('From gallery'),
            ),
          ]),
        ],
      ),
    );
  }

  Widget photoTile(int index, double height) {
    final photo = photos[index];
    final colors = Theme.of(context).colorScheme;
    return Stack(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            width: double.infinity,
            height: height,
            child: Tooltip(
              message: index == 0
                  ? 'Cover photo'
                  : 'Make photo ${index + 1} the cover',
              child: InkWell(
                onTap: busy || index == 0
                    ? null
                    : () => setState(() => photos
                      ..remove(photo)
                      ..insert(0, photo)),
                child: ItemPhoto(photo: photo, category: category),
              ),
            ),
          ),
        ),
        if (index == 0)
          Positioned(
            left: 8,
            bottom: 8,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.primary,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                child: Text('Cover', style: TextStyle(color: colors.onPrimary)),
              ),
            ),
          ),
        Positioned(
          top: 0,
          right: 0,
          child: IconButton.filledTonal(
            tooltip: 'Remove photo ${index + 1}',
            icon: const Icon(Icons.close, size: 18),
            onPressed: busy
                ? null
                : () {
                    setState(() => photos.remove(photo));
                    photoField.currentState?.didChange(photos.length);
                  },
          ),
        ),
      ],
    );
  }

  Widget conditionField(ColorScheme colors) => choice<ItemCondition>(
        label: 'Condition',
        value: condition,
        validator: (value) => value == null ? 'Choose a condition' : null,
        builder: (select) => RadioGroup<ItemCondition>(
          groupValue: condition,
          onChanged: (value) {
            select(value);
            setState(() => condition = value);
          },
          child: Column(
            spacing: 8,
            children: [
              for (final value in ItemCondition.values.reversed)
                RadioListTile(
                  value: value,
                  enabled: !busy,
                  shape: outline(condition == value),
                  tileColor: condition == value
                      ? colors.primaryContainer
                      : colors.surfaceContainerLowest,
                  title: Text(value.label),
                  subtitle: Text(value.meaning),
                ),
            ],
          ),
        ),
      );

  Widget faultsField() => choice<bool>(
        label: 'Faults',
        value: hasFaults,
        validator: (value) =>
            value == null ? 'Say whether it has any faults' : null,
        builder: (select) => tiles(2, [
          for (final (label, icon, value) in [
            ('No known faults', Icons.verified_outlined, false),
            ('Has faults', Icons.report_problem_outlined, true),
          ])
            choiceTile(
              icon: icon,
              label: label,
              selected: hasFaults == value,
              onTap: () {
                select(value);
                setState(() => hasFaults = value);
              },
            ),
        ]),
      );

  Widget page(int index, String title, String subtitle, List<Widget> children) {
    final text = Theme.of(context).textTheme;
    // Not a lazy list, which would skip checking fields off screen.
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Form(
        key: forms[index],
        autovalidateMode: AutovalidateMode.onUserInteractionIfError,
        // Without it, coloured tiles paint over the step bar when scrolled.
        child: Material(
            type: MaterialType.transparency,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 20,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(title, style: text.headlineSmall),
                    Text(subtitle, style: text.bodyLarge),
                  ],
                ),
                ...children,
              ],
            )),
      ),
    );
  }

  List<Widget> pages(ColorScheme colors) => [
        page(0, 'Show your item', 'Good photos get more trades.',
            [photoPicker()]),
        page(1, 'What are you offering?', 'Pick a category, then name it.', [
          categoryField('Category', category,
              (value) => setState(() => category = value)),
          textField(
            label: 'Brand and model',
            hint: itemCategories[category]?.example,
            value: have,
            onChanged: (value) => have = value,
            validator: (_) => have.isEmpty ? 'Enter your item' : null,
          ),
          for (final spec
              in itemCategories[category]?.specs ?? const <ItemSpec>[])
            textField(
              // Two categories can share a label, such as Storage.
              key: ValueKey('$category/${spec.label}'),
              label: spec.required ? spec.label : '${spec.label} (optional)',
              hint: spec.example,
              value: specs[spec.label] ?? '',
              maxLength: 40,
              counter: false,
              onChanged: (value) => specs[spec.label] = value,
              validator: (_) =>
                  spec.required && (specs[spec.label] ?? '').isEmpty
                      ? 'Enter the ${spec.label.toLowerCase()}'
                      : null,
            ),
        ]),
        page(2, 'What condition is it in?', 'The other trader will check it.', [
          conditionField(colors),
          faultsField(),
          if (hasFaults ?? false)
            textField(
              label: 'What is wrong with it?',
              hint: 'Scratch on the screen, weak battery',
              value: faults,
              minLines: 2,
              maxLength: 300,
              onChanged: (value) => faults = value,
              validator: (_) => faults.isEmpty ? 'Describe the faults' : null,
            ),
        ]),
        page(3, 'A few more details', 'What a trader would ask you.', [
          choice<Object>(
            label: "What's included",
            value: null,
            builder: (_) => Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final extra in extras)
                  FilterChip(
                    label: Text(extra),
                    selected: included.contains(extra),
                    onSelected: busy
                        ? null
                        : (on) => setState(() =>
                            on ? included.add(extra) : included.remove(extra)),
                  ),
              ],
            ),
          ),
          textField(
            label: 'Description',
            hint: 'Its age, how you used it and why you are swapping it',
            value: description,
            minLines: 3,
            maxLength: 1000,
            onChanged: (value) => description = value,
            validator: (_) => description.isEmpty ? 'Describe your item' : null,
          ),
          placeField(
            label: 'Where you are',
            helper: 'Everyone can see this. Do not enter your address.',
            value: area,
            onChanged: (value) => area = value,
            validator: (_) =>
                area.length < 2 ? 'Enter the area you are in' : null,
          ),
          placeField(
            label: 'Where you are going (optional)',
            helper: 'We also match you with traders there. '
                'Everyone can see this.',
            value: destination,
            onChanged: (value) => destination = value,
            validator: (_) =>
                destination.length == 1 ? 'Enter at least 2 characters' : null,
          ),
        ]),
        page(4, 'What do you want for it?',
            'We match you with traders who have it.', [
          categoryField('Wanted category', wantCategory,
              (value) => setState(() => wantCategory = value)),
          textField(
            key: const ValueKey('wantItem'),
            label: wantCategory == 'Other'
                ? 'Wanted brand or model'
                : 'Wanted brand or model (optional)',
            helper: 'Only the brand and model. '
                'Matches items whose name has all these words.',
            value: wantItem,
            onChanged: (value) => wantItem = value,
            validator: validateWantItem,
          ),
          choice<Object>(
            label: 'Minimum condition',
            value: null,
            builder: (_) => Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final (label, value) in const [
                  ('Any', null),
                  ('Good or better', ItemCondition.good),
                  ('Like new or better', ItemCondition.likeNew),
                  ('New only', ItemCondition.brandNew),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: minCondition == value,
                    onSelected: busy
                        ? null
                        : (_) => setState(() => minCondition = value),
                  ),
              ],
            ),
          ),
        ]),
        // Only complete, and so only built, once every step has passed.
        if (isLast)
          ListingDetails(
            item: have,
            details: draft().details,
            wants: draft().wantSummary,
          )
        else
          const SizedBox.shrink(),
      ];

  String get stepLabel =>
      'Step ${step + 1} of ${_steps.length} · ${_steps[step].$1}';

  Widget stepIcons(ColorScheme colors) => Row(
        children: [
          for (final (index, (name, icon)) in _steps.indexed) ...[
            if (index > 0)
              Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  height: 2,
                  color: index <= step ? colors.primary : colors.outlineVariant,
                ),
              ),
            Semantics(
              selected: index == step,
              child: Tooltip(
                message: name,
                child: InkResponse(
                  onTap: busy ? null : () => goTo(index),
                  radius: 24,
                  child: SizedBox(
                    width: 40,
                    height: 48,
                    child: Center(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: index == step
                              ? colors.primary
                              : index < step
                                  ? colors.primaryContainer
                                  : colors.surfaceContainerLowest,
                          border: Border.all(
                            color: index <= step
                                ? colors.primary
                                : colors.outlineVariant,
                          ),
                        ),
                        child: Icon(
                          index < step ? Icons.check : icon,
                          size: 18,
                          color: index == step
                              ? colors.onPrimary
                              : index < step
                                  ? colors.onPrimaryContainer
                                  : colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      );

  Widget stepBar(ColorScheme colors) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Column(
          spacing: 4,
          children: [stepIcons(colors), Text(stepLabel)],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final isNew = widget.listing == null || widget.listing!.status == 'draft';
    final colors = Theme.of(context).colorScheme;
    // A phone on its side has no height to spare for a separate step bar.
    final compact = MediaQuery.sizeOf(context).height < 500;
    return PopScope(
      // Back goes to the previous step, and leaves only from the first.
      canPop: !saving && step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) goTo(step - 1);
      },
      child: Scaffold(
        appBar: AppBar(
          title: compact
              ? Row(
                  spacing: 16,
                  children: [
                    Expanded(
                      child: Text(stepLabel,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium),
                    ),
                    SizedBox(width: 264, child: stepIcons(colors)),
                  ],
                )
              : Text(isNew ? 'New listing' : 'Edit listing'),
          scrolledUnderElevation: 0,
          actions: [
            if (widget.onSaveDraft != null)
              TextButton(
                onPressed: busy ? null : saveDraft,
                child: const Text('Save draft'),
              ),
          ],
        ),
        body: Theme(
          data: Theme.of(context).copyWith(
            inputDecorationTheme: InputDecorationTheme(
              filled: true,
              fillColor: colors.surfaceContainerLowest,
              border:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
            ),
          ),
          child: Column(
            children: [
              if (!compact) stepBar(colors),
              // Keeps every step alive, so going back loses nothing.
              Expanded(
                child: IndexedStack(
                  index: step,
                  sizing: StackFit.expand,
                  children: pages(colors),
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: ActionBar(
          error: error,
          actions: [
            Row(
              spacing: 12,
              children: [
                if (step > 0)
                  OutlinedButton(
                    onPressed: busy ? null : () => goTo(step - 1),
                    child: const Text('Back'),
                  ),
                Expanded(
                  child: FilledButton(
                    onPressed: busy
                        ? null
                        : isLast
                            ? submit
                            : () => goTo(step + 1),
                    child: Text(saving
                        ? 'Saving...'
                        : !isLast
                            ? 'Next'
                            : isNew
                                ? 'Publish'
                                : 'Save'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
