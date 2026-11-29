import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../engine/dates.dart';
import '../utils/format.dart';
import 'common.dart';

/// Formu geniş ekranda iletişim kutusu, dar ekranda tam ekran olarak açar.
Future<T?> showFormSheet<T>(BuildContext context, Widget form) {
  if (isWide(context)) {
    return showDialog<T>(
      context: context,
      builder: (_) => Dialog(
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560, maxHeight: 760), child: form),
      ),
    );
  }
  return showDialog<T>(
    context: context,
    builder: (_) => Dialog.fullscreen(child: form),
  );
}

/// Başlık + kaydırılabilir alanlar + Kaydet/Vazgeç. [onSave] hata fırlatırsa
/// form açık kalır ve hata gösterilir.
class FormScaffold extends StatefulWidget {
  const FormScaffold({
    super.key,
    required this.title,
    required this.children,
    required this.onSave,
    this.onDelete,
    this.saveLabel = 'Kaydet',
    this.formKey,
  });

  final String title;
  final List<Widget> children;
  final Future<void> Function() onSave;
  final Future<void> Function()? onDelete;
  final String saveLabel;
  final GlobalKey<FormState>? formKey;

  @override
  State<FormScaffold> createState() => _FormScaffoldState();
}

class _FormScaffoldState extends State<FormScaffold> {
  late final _key = widget.formKey ?? GlobalKey<FormState>();
  bool _busy = false;
  String? _error;

  Future<void> _run(Future<void> Function() f, {bool validate = true}) async {
    if (validate && !(_key.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await f();
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 8, 8),
          child: Row(
            children: [
              Expanded(child: Text(widget.title, style: theme.textTheme.titleLarge)),
              IconButton(tooltip: 'Kapat', onPressed: _busy ? null : () => Navigator.pop(context), icon: const Icon(Icons.close)),
            ],
          ),
        ),
        Flexible(
          child: Form(
            key: _key,
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              children: [
                for (var i = 0; i < widget.children.length; i++) ...[if (i > 0) const SizedBox(height: 14), widget.children[i]],
                if (_error != null) ...[const SizedBox(height: 14), Text(_error!, style: TextStyle(color: theme.colorScheme.error))],
              ],
            ),
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
          child: Row(
            children: [
              if (widget.onDelete != null)
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
                  onPressed: _busy
                      ? null
                      : () async {
                          final ok = await confirm(context, title: 'Silinsin mi?', message: 'Bu kayıt kalıcı olarak silinecek.');
                          if (ok) await _run(widget.onDelete!, validate: false);
                        },
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Sil'),
                ),
              const Spacer(),
              TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Vazgeç')),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _busy ? null : () => _run(widget.onSave),
                child: _busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(widget.saveLabel),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class AmountField extends StatelessWidget {
  const AmountField({
    super.key,
    required this.controller,
    required this.label,
    this.required = true,
    this.allowZero = false,
    this.helper,
    this.onChanged,
  });

  final TextEditingController controller;
  final String label;
  final bool required;
  final bool allowZero;
  final String? helper;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      decoration: InputDecoration(labelText: label, suffixText: '₺', helperText: helper),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
      onChanged: onChanged,
      validator: (v) {
        if ((v ?? '').trim().isEmpty) return required ? 'Tutar girin' : null;
        final a = parseAmount(v!);
        if (a == null) return 'Geçersiz tutar (ör. 12.500,75)';
        if (a < 0 || (!allowZero && a == 0)) return 'Sıfırdan büyük olmalı';
        return null;
      },
    );
  }
}

/// Kuruş değeri; boşsa null.
int? amountOf(TextEditingController c) => c.text.trim().isEmpty ? null : parseAmount(c.text);

TextEditingController amountController(int? kurus) => TextEditingController(text: kurus == null ? '' : amountInput(kurus));

class RateField extends StatelessWidget {
  const RateField({super.key, required this.controller, required this.label, this.helper, this.max = 100});

  final TextEditingController controller;
  final String label;
  final String? helper;
  final double max;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      decoration: InputDecoration(labelText: label, prefixText: '% ', helperText: helper),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
      validator: (v) {
        final r = parseRate(v ?? '');
        if (r == null) return 'Oran girin';
        if (r < 0 || r * 100 > max) return '0 ile $max arası';
        return null;
      },
    );
  }
}

class IntField extends StatelessWidget {
  const IntField({super.key, required this.controller, required this.label, this.min = 0, this.max = 9999, this.helper});

  final TextEditingController controller;
  final String label;
  final int min;
  final int max;
  final String? helper;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      decoration: InputDecoration(labelText: label, helperText: helper),
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      validator: (v) {
        final n = int.tryParse(v ?? '');
        if (n == null) return 'Sayı girin';
        if (n < min || n > max) return '$min ile $max arası';
        return null;
      },
    );
  }
}

class DateField extends StatelessWidget {
  const DateField({super.key, required this.label, required this.value, required this.onChanged, this.first, this.last});

  final String label;
  final DateTime value;
  final ValueChanged<DateTime> onChanged;
  final DateTime? first;
  final DateTime? last;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(4),
      onTap: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: value,
          firstDate: first ?? DateTime(2015),
          lastDate: last ?? DateTime(2045),
          locale: const Locale('tr', 'TR'),
        );
        if (picked != null) onChanged(dateOnly(picked));
      },
      child: InputDecorator(
        decoration: InputDecoration(labelText: label, suffixIcon: const Icon(Icons.calendar_today_outlined, size: 18)),
        child: Text(dateTr(value)),
      ),
    );
  }
}

/// Formda hesaplanan, elle girilmeyen değer.
class ReadOnlyField extends StatelessWidget {
  const ReadOnlyField({super.key, required this.label, required this.value, this.helper});

  final String label;
  final String value;
  final String? helper;

  @override
  Widget build(BuildContext context) {
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        helperText: helper,
        filled: true,
        suffixIcon: const Icon(Icons.calculate_outlined, size: 18),
      ),
      child: Text(value),
    );
  }
}

/// Ay seçici: [center] etrafında -[back]..+[forward] ay.
class MonthField extends StatelessWidget {
  const MonthField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    required this.center,
    this.back = 24,
    this.forward = 24,
    this.helper,
  });

  final String label;
  final YearMonth value;
  final ValueChanged<YearMonth> onChanged;
  final YearMonth center;
  final int back;
  final int forward;
  final String? helper;

  @override
  Widget build(BuildContext context) {
    final items = [for (var i = -back; i <= forward; i++) center.plus(i)];
    if (!items.contains(value)) items.add(value);
    items.sort();
    return DropdownButtonFormField<YearMonth>(
      initialValue: value,
      decoration: InputDecoration(labelText: label, helperText: helper),
      items: [for (final m in items) DropdownMenuItem(value: m, child: Text(monthTr(m)))],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }
}

/// İki alanı geniş ekranda yan yana, dar ekranda alt alta dizer.
class FieldRow extends StatelessWidget {
  const FieldRow({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth < 420) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(height: 14), children[i]],
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(width: 12), Expanded(child: children[i])],
          ],
        );
      },
    );
  }
}
