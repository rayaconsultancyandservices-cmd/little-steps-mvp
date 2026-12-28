import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../state/app_state.dart';
import '../widgets/class_syllabus.dart';
import 'admin_state.dart';
import 'admin_widgets.dart';

/// Students: सर्व classes चे students – add / edit / delete.
class AdminStudentsScreen extends StatefulWidget {
  const AdminStudentsScreen({super.key});

  @override
  State<AdminStudentsScreen> createState() => _AdminStudentsScreenState();
}

class _AdminStudentsScreenState extends State<AdminStudentsScreen> {
  final _search = TextEditingController();
  String _q = '';
  String? _classFilter; // null = सर्व classes

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _openForm({ChildInfo? existing}) async {
    final s = AdminState.instance;
    if (s.classes.isEmpty) {
      adminSnack(context, 'Create a class first (Classes tab).', error: true);
      return;
    }
    final result = await showDialog<(ChildInfo, String?, String?)>(
      context: context,
      builder: (_) => _StudentForm(existing: existing, defaultClassId: _classFilter),
    );
    if (result == null) return;
    try {
      final (student, syllabus, photo) = result;
      final students = FirebaseFirestore.instance.collection('students');
      if (existing == null && photo != null) {
        await students.add({...student.toMap(), 'profilePhoto': photo});
      } else {
        await s.saveStudent(student, isNew: existing == null);
        if (photo != null) {
          await students.doc(student.id).update({'profilePhoto': photo});
        }
      }
      if (syllabus != null) {
        await saveClassSyllabus(student.classId, syllabus);
      }
      if (mounted) {
        adminSnack(context, existing == null ? 'Student added' : 'Student updated');
      }
    } catch (e) {
      if (mounted) adminSnack(context, '$e', error: true);
    }
  }

  Future<void> _delete(ChildInfo c) async {
    final ok = await adminConfirm(
      context,
      title: 'Delete ${c.name}?',
      message: 'The student record will be removed. The parent will no '
          'longer be able to see this child in the Parent app.',
    );
    if (!ok) return;
    try {
      await AdminState.instance.deleteStudent(c.id);
      if (mounted) adminSnack(context, 'Student deleted');
    } catch (e) {
      if (mounted) adminSnack(context, '$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AdminState.instance,
      builder: (context, _) {
        final s = AdminState.instance;
        final list = s.students.where((c) {
          if (_classFilter != null && c.classId != _classFilter) return false;
          if (_q.isEmpty) return true;
          return '${c.name} ${c.parentName} ${c.parentEmail} ${c.rollNo}'
              .toLowerCase()
              .contains(_q);
        }).toList();

        return AdminPage(
          title: 'Students',
          subtitle: '${list.length} of ${s.students.length} students',
          actions: [
            AdminSearchField(
              controller: _search,
              hint: 'Search student or parent…',
              onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
            ),
            AdminDropdown<String?>(
              label: 'Class',
              width: 190,
              value: _classFilter,
              items: [
                const DropdownMenuItem<String?>(
                    value: null, child: Text('All classes')),
                for (final c in s.classes)
                  DropdownMenuItem<String?>(value: c.id, child: Text(c.className)),
              ],
              onChanged: (v) => setState(() => _classFilter = v),
            ),
            FilledButton.icon(
              style: adminPrimaryButton(),
              onPressed: () => _openForm(),
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: const Text('Add student'),
            ),
          ],
          child: Column(
            children: [
              ErrorBanner(s.lastError),
              AdminCard(
                child: AdminTable(
                  emptyText: s.students.isEmpty
                      ? 'No students yet. Add students here.'
                      : 'No student matches the filter.',
                  columns: const [
                    'Roll',
                    'Name',
                    'Class',
                    'Gender',
                    'Age',
                    'Parent',
                    'Parent email',
                    'Parent app',
                    '',
                  ],
                  rows: [
                    for (final c in list)
                      DataRow(cells: [
                        cellText('${c.rollNo}'),
                        cellText(c.name, bold: true),
                        cellText(c.className),
                        cellText(c.gender),
                        cellText(c.ageLabel(DateTime.now())),
                        cellText(c.parentName),
                        cellText(c.parentEmail),
                        DataCell(s.parentJoined(c)
                            ? const StatusChip('Joined', AdminColors.green)
                            : const StatusChip('Not yet', AdminColors.orange)),
                        DataCell(Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Edit',
                              icon: const Icon(Icons.edit_outlined, size: 19),
                              onPressed: () => _openForm(existing: c),
                            ),
                            IconButton(
                              tooltip: 'Delete',
                              icon: const Icon(Icons.delete_outline_rounded,
                                  size: 19, color: AdminColors.red),
                              onPressed: () => _delete(c),
                            ),
                          ],
                        )),
                      ]),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _StudentForm extends StatefulWidget {
  const _StudentForm({this.existing, this.defaultClassId});

  final ChildInfo? existing;
  final String? defaultClassId;

  @override
  State<_StudentForm> createState() => _StudentFormState();
}

class _StudentFormState extends State<_StudentForm> {
  static const _bloodGroups = ['A+', 'A-', 'B+', 'B-', 'O+', 'O-', 'AB+', 'AB-'];

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _roll;
  late final TextEditingController _parent;
  late final TextEditingController _email;
  late final TextEditingController _phone;
  late final TextEditingController _allergy;
  late final TextEditingController _pickup;

  String? _classId;
  String? _syllabus; // null = बदल केला नाही
  String _gender = 'Boy';
  String? _blood;
  DateTime? _dob;

  Uint8List? _photo; // नवीन निवडलेला profile photo
  bool _hasPhoto = false; // आधीच save आहे का
  bool _consent = false;

  Future<void> _loadHasPhoto(String id) async {
    final doc =
    await FirebaseFirestore.instance.collection('students').doc(id).get();
    if (!mounted) return;
    setState(() => _hasPhoto =
        (doc.data()?['profilePhoto'] ?? '').toString().isNotEmpty);
  }

  Future<void> _pickPhoto() async {
    final picked = await FilePicker.platform
        .pickFiles(type: FileType.image, withData: true);
    final bytes = picked?.files.first.bytes;
    if (bytes == null) return;
    final decoded = img.decodeImage(bytes);
    if (!mounted) return;
    if (decoded == null) {
      adminSnack(context, 'Use a JPG or PNG photo.', error: true);
      return;
    }
    // Firestore document लहान ठेवण्यासाठी फोटो लहान करतो.
    var photo = img.bakeOrientation(decoded);
    if (photo.width > 640 || photo.height > 640) {
      photo = photo.width >= photo.height
          ? img.copyResize(photo, width: 640)
          : img.copyResize(photo, height: 640);
    }
    setState(() => _photo = img.encodeJpg(photo, quality: 80));
  }

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    final s = AdminState.instance;
    _name = TextEditingController(text: e?.name ?? '');
    _parent = TextEditingController(text: e?.parentName ?? '');
    _email = TextEditingController(text: e?.parentEmail ?? '');
    _phone = TextEditingController(
      text: (e != null && e.contacts.isNotEmpty) ? e.contacts.first.phone : '',
    );
    _allergy = TextEditingController(text: e?.allergyNote ?? '');
    _pickup = TextEditingController(text: e?.pickupNote ?? '');

    _classId = e?.classId ?? widget.defaultClassId;
    if (_classId != null && !s.classes.any((c) => c.id == _classId)) {
      _classId = null;
    }
    _classId ??= s.classes.isNotEmpty ? s.classes.first.id : null;

    _roll = TextEditingController(
      text: e != null
          ? '${e.rollNo}'
          : '${_classId == null ? 1 : s.nextRollFor(_classId!)}',
    );
    if (e != null) {
      _gender = (e.gender == 'Girl') ? 'Girl' : 'Boy';
      _blood = _bloodGroups.contains(e.bloodGroup) ? e.bloodGroup : null;
      _dob = e.dob;
      _loadHasPhoto(e.id);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _roll.dispose();
    _parent.dispose();
    _email.dispose();
    _phone.dispose();
    _allergy.dispose();
    _pickup.dispose();
    super.dispose();
  }

  Future<void> _pickDob() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _dob ?? DateTime(now.year - 3, 1, 1),
      firstDate: DateTime(now.year - 12),
      lastDate: now,
    );
    if (d != null) setState(() => _dob = d);
  }

  void _submit() {
    if (!_formKey.currentState!.validate() || _classId == null) return;
    final s = AdminState.instance;
    final cls = s.classes.firstWhere((c) => c.id == _classId);
    final phone = _phone.text.trim();
    final e = widget.existing;
    if (_photo != null && !_consent) {
      adminSnack(context, 'Tick the parent consent box to save the photo.',
          error: true);
      return;
    }

    Navigator.pop(
      context,
      (ChildInfo(
        id: e?.id ?? '',
        name: _name.text.trim(),
        className: cls.className,
        classId: cls.id,
        rollNo: int.tryParse(_roll.text.trim()) ?? s.nextRollFor(cls.id),
        dob: _dob ?? DateTime(DateTime.now().year - 3, 1, 1),
        bloodGroup: _blood ?? '',
        gender: _gender,
        allergyNote: _allergy.text.trim(),
        parentName: _parent.text.trim(),
        parentEmail: _email.text.trim().toLowerCase(),
        pickupNote: _pickup.text.trim(),
        contacts: phone.isEmpty
            ? const []
            : [ParentContact(_parent.text.trim(), 'Parent', phone)],
      ), _syllabus, _photo == null ? null : base64Encode(_photo!)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AdminState.instance;
    final isEdit = widget.existing != null;

    return AlertDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      title: Text(isEdit ? 'Edit student' : 'Add student'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                dialogField(_name, 'Student name', required: true),
                Row(
                  children: [
                    CircleAvatar(
                      radius: 28,
                      backgroundImage:
                      _photo == null ? null : MemoryImage(_photo!),
                      child: _photo == null
                          ? Icon(_hasPhoto
                          ? Icons.check_rounded
                          : Icons.person_rounded)
                          : null,
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton.icon(
                      onPressed: _pickPhoto,
                      icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                      label: Text(_hasPhoto || _photo != null
                          ? 'Change profile picture'
                          : 'Add profile picture'),
                    ),
                  ],
                ),
                if (_photo != null)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: _consent,
                    onChanged: (v) => setState(() => _consent = v ?? false),
                    title: const Text(
                        'Parent has agreed to face attendance for this child'),
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: DropdownButtonFormField<String>(
                          // ignore: deprecated_member_use
                          value: _classId,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Class'),
                          items: [
                            for (final c in s.classes)
                              DropdownMenuItem(
                                value: c.id,
                                child: Text(c.className),
                              ),
                          ],
                          onChanged: (v) => setState(() {
                            _classId = v;
                            _syllabus = null;
                            if (!isEdit && v != null) {
                              _roll.text = '${s.nextRollFor(v)}';
                            }
                          }),
                          validator: (v) => v == null ? 'Required' : null,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 110,
                      child: dialogField(
                        _roll,
                        'Roll no',
                        keyboard: TextInputType.number,
                        validator: (v) =>
                        int.tryParse((v ?? '').trim()) == null ? 'Number' : null,
                      ),
                    ),
                  ],
                ),
                if (_classId != null)
                  SyllabusField(
                    key: ValueKey(_classId),
                    classId: _classId!,
                    onChanged: (v) => _syllabus = v,
                  ),
                Row(
                  children: [
                    for (final g in const ['Boy', 'Girl']) ...[
                      ChoiceChip(
                        label: Text(g),
                        selected: _gender == g,
                        onSelected: (_) => setState(() => _gender = g),
                      ),
                      const SizedBox(width: 8),
                    ],
                    const Spacer(),
                    OutlinedButton.icon(
                      onPressed: _pickDob,
                      icon: const Icon(Icons.cake_outlined, size: 18),
                      label: Text(_dob == null ? 'Date of birth' : fmtDate(_dob)),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: DropdownButtonFormField<String?>(
                    // ignore: deprecated_member_use
                    value: _blood,
                    decoration: const InputDecoration(labelText: 'Blood group'),
                    items: [
                      const DropdownMenuItem<String?>(
                          value: null, child: Text('Not set')),
                      for (final b in _bloodGroups)
                        DropdownMenuItem<String?>(value: b, child: Text(b)),
                    ],
                    onChanged: (v) => setState(() => _blood = v),
                  ),
                ),
                dialogField(_allergy, 'Allergy / medical note'),
                const Divider(),
                const SizedBox(height: 8),
                dialogField(_parent, 'Parent name', required: true),
                dialogField(
                  _email,
                  'Parent email (used for Parent app login)',
                  keyboard: TextInputType.emailAddress,
                  validator: (v) {
                    final t = (v ?? '').trim();
                    if (t.isEmpty) return 'Required';
                    return t.contains('@') ? null : 'Enter a valid email';
                  },
                ),
                dialogField(_phone, 'Parent phone', keyboard: TextInputType.phone),
                dialogField(_pickup, 'Pickup note', maxLines: 2),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: adminPrimaryButton(),
          onPressed: _submit,
          child: Text(isEdit ? 'Save' : 'Add student'),
        ),
      ],
    );
  }
}