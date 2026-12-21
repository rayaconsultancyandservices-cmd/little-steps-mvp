import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../widgets/class_syllabus.dart';
import 'admin_learning_models.dart' show kSubjects;
import 'admin_state.dart';
import 'admin_widgets.dart';

/// Teachers: Admin इथून Teacher जोडतो (email + password + classes + subjects).
/// users/{uid}.classIds = सर्व classes, users/{uid}.classId = Class teacher ची class.
/// Teacher app मध्ये फक्त इथे जोडलेल्या email नेच login होतं.
///
/// CHANGED: "Add teacher" बटण + dialog जोडलं. Teacher स्वतः register करत नाही.
class AdminTeachersScreen extends StatefulWidget {
  const AdminTeachersScreen({super.key});

  @override
  State<AdminTeachersScreen> createState() => _AdminTeachersScreenState();
}

class _AdminTeachersScreenState extends State<AdminTeachersScreen> {
  final _search = TextEditingController();
  String _q = '';
  bool _busy = false; // Teacher बनत असताना बटण बंद ठेवतो

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  // ===================================================================
  // NEW: ADD TEACHER
  // ===================================================================

  /// Firebase Auth error -> समजेल असा message.
  String _authError(Object e) {
    if (e is FirebaseAuthException) {
      switch (e.code) {
        case 'email-already-in-use':
          return 'This email already has an account (maybe a Parent or '
              'another Teacher). Use a different email.';
        case 'invalid-email':
          return 'Please enter a valid email address.';
        case 'weak-password':
          return 'Password is too weak (minimum 6 characters).';
        case 'operation-not-allowed':
          return 'Email/Password sign-in is disabled in Firebase Console '
              '(Authentication -> Sign-in method).';
        case 'network-request-failed':
          return 'No internet connection.';
      }
      return e.message ?? 'Could not create login (${e.code}).';
    }
    if (e is FirebaseException && e.code == 'permission-denied') {
      return 'Permission denied. Please check the Firestore rules.';
    }
    return e.toString();
  }

  /// Teacher चं Firebase login बनवतो आणि `users/{uid}` + `classes/{id}` लिहितो.
  ///
  /// महत्त्वाचं: Admin स्वतः login असताना `createUserWithEmailAndPassword`
  /// चालवलं तर Admin चा session सुटतो. म्हणून एक वेगळी (secondary) Firebase app
  /// वापरतो; काम झालं की ती delete करतो. Admin login तसाच राहतो.
  Future<void> _createTeacher(_NewTeacherData d) async {
    const appName = 'teacherCreator';
    FirebaseApp app;
    try {
      app = await Firebase.initializeApp(
        name: appName,
        options: Firebase.app().options,
      );
    } on FirebaseException catch (e) {
      if (e.code == 'duplicate-app') {
        app = Firebase.app(appName);
      } else {
        rethrow;
      }
    }

    User? created;
    try {
      final auth = FirebaseAuth.instanceFor(app: app);
      final cred = await auth.createUserWithEmailAndPassword(
        email: d.email,
        password: d.password,
      );
      created = cred.user!;

      final db = FirebaseFirestore.instance; // Admin चा session
      final batch = db.batch();
      batch.set(db.collection('users').doc(created.uid), {
        'role': 'teacher',
        'name': d.name,
        'email': d.email,
        'phone': d.phone,
        'employeeId': d.employeeId,
        'schoolName': d.cls.schoolName,
        'className': d.cls.className,
        'classId': d.cls.id,
        'classIds': d.classIds,
        'assignedSubjects': d.subjects,
        'approved': true,
        'createdBy': FirebaseAuth.instance.currentUser?.uid ?? '',
        'createdAt': Timestamp.now(),
        'assignmentUpdatedAt': FieldValue.serverTimestamp(),
      });
      batch.set(
        db.collection('classes').doc(d.cls.id),
        {
          'teacherName': d.name,
          'teacherUid': created.uid,
          'className': d.cls.className,
          'schoolName': d.cls.schoolName,
        },
        SetOptions(merge: true),
      );
      await batch.commit();

      created = null; // सगळं यशस्वी
      await auth.signOut();
    } catch (e) {
      // Firestore लिहिता आलं नाही तर अर्धवट बनलेला login काढून टाकतो,
      // म्हणजे Admin ला तोच email परत वापरता येतो.
      try {
        await created?.delete();
      } catch (_) {}
      rethrow;
    } finally {
      try {
        await app.delete();
      } catch (_) {}
    }
  }

  Future<void> _addTeacher() async {
    final s = AdminState.instance;
    if (s.classes.isEmpty) {
      adminSnack(context, 'Create a class first (Classes tab).', error: true);
      return;
    }

    final data = await showDialog<_NewTeacherData>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AddTeacherDialog(
        classes: s.classes,
        existingEmails: {for (final t in s.teachers) t.email.toLowerCase()},
      ),
    );
    if (data == null) return;

    setState(() => _busy = true);
    try {
      await _createTeacher(data);
      if (!mounted) return;
      adminSnack(
          context, '${data.name} added to ${_classNames(data.classIds)}');
      await _showCredentials(data);
    } catch (e) {
      if (mounted) adminSnack(context, _authError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Teacher ला द्यायचा email + password एकदा दाखवतो (Copy करता येतो).
  Future<void> _showCredentials(_NewTeacherData d) {
    final text = 'Teacher app login\nEmail: ${d.email}\nPassword: ${d.password}';
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: const Text('Teacher added'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Share these login details with the teacher. They can login '
                    'in the Teacher app with this email only.',
                style: TextStyle(fontSize: 12.5, color: AdminColors.muted),
              ),
              const SizedBox(height: 12),
              SelectableText(
                text,
                style: const TextStyle(
                    fontWeight: FontWeight.w700, fontSize: 14, height: 1.6),
              ),
              const SizedBox(height: 8),
              const Text(
                'The password is not shown again. The teacher can change it '
                    'with "Forgot password" on the login screen.',
                style: TextStyle(fontSize: 11, color: AdminColors.muted),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: text));
              if (ctx.mounted) adminSnack(ctx, 'Copied');
            },
            child: const Text('Copy'),
          ),
          FilledButton(
            style: adminPrimaryButton(),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  // ===================================================================
  // ASSIGN CLASS / SUBJECTS (आधीप्रमाणेच)
  // ===================================================================
  // सर्व teachers चे classIds table मध्ये live दाखवण्यासाठी.
  final _teacherDocs = FirebaseFirestore.instance
      .collection('users')
      .where('role', isEqualTo: 'teacher')
      .snapshots();

  String _classNames(Iterable<String> ids) => AdminState.instance.classes
      .where((c) => ids.contains(c.id))
      .map((c) => c.className)
      .join(', ');

  Future<void> _assign(AdminTeacher t) async {
    final s = AdminState.instance;
    if (s.classes.isEmpty) {
      adminSnack(context, 'Create a class first (Classes tab).', error: true);
      return;
    }
    final Map<String, dynamic> data;
    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(t.uid)
          .get();
      data = doc.data() ?? {};
    } catch (e) {
      // जुनी माहिती वाचता आली नाही तर रिकामी save होऊ नये.
      if (mounted) adminSnack(context, _authError(e), error: true);
      return;
    }
    if (!mounted) return;

    final existing = {for (final c in s.classes) c.id};
    final classIds = <String>{t.classId, ..._strings(data['classIds'])}
        .where(existing.contains)
        .toSet();
    String? selected = classIds.contains(t.classId) ? t.classId : null;
    String? syllabus; // null = बदल केला नाही
    final selectedSubjects = <String>{..._strings(data['assignedSubjects'])};

    final chosen = await showDialog<AdminClass>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          title: Text('Assign classes to ${t.name}'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _ClassPicker(
                    classes: s.classes,
                    selected: classIds,
                    primary: selected,
                    onChanged: (primary) => setD(() {
                      if (primary != selected) syllabus = null;
                      selected = primary;
                    }),
                  ),
                  const SizedBox(height: 12),
                  if (selected != null)
                    SyllabusField(
                      key: ValueKey(selected),
                      classId: selected!,
                      onChanged: (v) => syllabus = v,
                    ),
                  const SizedBox(height: 14),
                  const Text('Assigned subjects',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 0,
                    children: [
                      for (final subject in kSubjects)
                        SizedBox(
                          width: 185,
                          child: CheckboxListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Text(subject,
                                style: const TextStyle(fontSize: 13)),
                            value: selectedSubjects.contains(subject),
                            onChanged: (checked) => setD(() {
                              if (checked == true) {
                                selectedSubjects.add(subject);
                              } else {
                                selectedSubjects.remove(subject);
                              }
                            }),
                          ),
                        ),
                    ],
                  ),
                  const Text(
                    'The teacher will see the selected classes in Syllabus. You can assign more than one class and subject.',
                    style: TextStyle(fontSize: 11, color: AdminColors.muted),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: adminPrimaryButton(),
              onPressed: selected == null
                  ? null
                  : () => Navigator.pop(
                ctx,
                s.classes.firstWhere((c) => c.id == selected),
              ),
              child: const Text('Assign'),
            ),
          ],
        ),
      ),
    );
    if (chosen == null) return;
    try {
      await s.assignTeacher(t, chosen);
      // Class teacher ची class बदलली तर जुन्या class वरून नाव काढतो.
      if (t.classId != chosen.id &&
          s.classes.any((c) => c.id == t.classId && c.teacherUid == t.uid)) {
        await FirebaseFirestore.instance
            .collection('classes')
            .doc(t.classId)
            .set({'teacherName': '', 'teacherUid': ''},
            SetOptions(merge: true));
      }
      await FirebaseFirestore.instance.collection('users').doc(t.uid).set({
        'classIds': classIds.toList()..sort(),
        'assignedSubjects': selectedSubjects.toList()..sort(),
        'assignmentUpdatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      final text = syllabus;
      if (text != null) await saveClassSyllabus(chosen.id, text);
      if (mounted) adminSnack(
          context, '${t.name} assigned to ${_classNames(classIds)}');
    } catch (e) {
      if (mounted) adminSnack(context, '$e', error: true);
    }
  }

  Future<void> _remove(AdminTeacher t) async {
    final ok = await adminConfirm(
      context,
      title: 'Remove ${t.name}?',
      message: 'This removes the teacher profile so they can no longer use '
          'the Teacher app. To fully delete the login, also delete the user '
          'in Firebase Console → Authentication.',
      confirmText: 'Remove',
    );
    if (!ok) return;
    try {
      await AdminState.instance.removeTeacher(t);
      if (mounted) adminSnack(context, 'Teacher removed');
    } catch (e) {
      if (mounted) adminSnack(context, '$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _teacherDocs,
      builder: (context, snap) => AnimatedBuilder(
        animation: AdminState.instance,
        builder: (context, _) {
          final s = AdminState.instance;
          final extra = <String, List<String>>{
            for (final d in snap.data?.docs ?? [])
              d.id: _strings(d.data()['classIds']),
          };
          String classesOf(AdminTeacher t) {
            final names = _classNames({t.classId, ...?extra[t.uid]});
            return names.isEmpty ? t.className : names;
          }

          final list = s.teachers.where((t) {
            if (_q.isEmpty) return true;
            return '${t.name} ${t.email} ${t.phone} ${t.employeeId} ${classesOf(t)}'
                .toLowerCase()
                .contains(_q);
          }).toList();

          return AdminPage(
            title: 'Teachers',
            subtitle: '${s.teachers.length} teachers added by Admin',
            actions: [
              AdminSearchField(
                controller: _search,
                hint: 'Search name, email, class…',
                onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
              ),
              // NEW: Add teacher बटण
              FilledButton.icon(
                style: adminPrimaryButton(),
                onPressed: _busy ? null : _addTeacher,
                icon: _busy
                    ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white),
                )
                    : const Icon(Icons.person_add_alt_1_rounded, size: 18),
                label: Text(_busy ? 'Adding…' : 'Add teacher'),
              ),
            ],
            child: Column(
              children: [
                ErrorBanner(s.lastError),
                AdminCard(
                  child: AdminTable(
                    emptyText: s.teachers.isEmpty
                        ? 'No teachers yet. Click "Add teacher" to create the '
                        'first teacher login.'
                        : 'No teacher matches your search.',
                    columns: const [
                      'Name',
                      'Email',
                      'Phone',
                      'Employee ID',
                      'Classes',
                      'School',
                      'Joined',
                      '',
                    ],
                    rows: [
                      for (final t in list)
                        DataRow(cells: [
                          cellText(t.name, bold: true),
                          cellText(t.email),
                          cellText(t.phone),
                          cellText(t.employeeId),
                          DataCell(t.className.isEmpty
                              ? const StatusChip('Not assigned', AdminColors.orange)
                              : StatusChip(classesOf(t), AdminColors.primary)),
                          cellText(t.schoolName),
                          cellText(fmtDate(t.createdAt)),
                          DataCell(PopupMenuButton<String>(
                            tooltip: 'Actions',
                            onSelected: (v) =>
                            v == 'assign' ? _assign(t) : _remove(t),
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                  value: 'assign', child: Text('Assign classes')),
                              PopupMenuItem(
                                  value: 'remove', child: Text('Remove teacher')),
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
      ),
    );
  }
}

List<String> _strings(Object? value) =>
    value is List ? value.map((e) => e.toString()).toList() : <String>[];

/// अनेक classes निवडणे + त्यापैकी Class teacher ची class.
class _ClassPicker extends StatelessWidget {
  const _ClassPicker({
    required this.classes,
    required this.selected,
    required this.primary,
    required this.onChanged,
  });

  final List<AdminClass> classes;
  final Set<String> selected; // इथेच add / remove होतं
  final String? primary;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final chosen = classes.where((c) => selected.contains(c.id)).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Classes *', style: TextStyle(fontWeight: FontWeight.w800)),
        for (final c in classes)
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(c.className, style: const TextStyle(fontSize: 13)),
            value: selected.contains(c.id),
            onChanged: (checked) {
              checked == true ? selected.add(c.id) : selected.remove(c.id);
              onChanged(selected.contains(primary)
                  ? primary
                  : (selected.isEmpty ? null : selected.first));
            },
          ),
        if (chosen.length > 1) ...[
          const SizedBox(height: 8),
          AdminDropdown<String>(
            label: 'Class teacher of',
            width: 380,
            value: primary,
            items: [
              for (final c in chosen)
                DropdownMenuItem(value: c.id, child: Text(c.className)),
            ],
            onChanged: onChanged,
          ),
          const Text(
            'Attendance, Diary, Photos आणि Messages याच class साठी चालतील.',
            style: TextStyle(fontSize: 11, color: AdminColors.muted),
          ),
        ],
      ],
    );
  }
}

// =====================================================================
// NEW: Add teacher dialog + data
// =====================================================================

class _NewTeacherData {
  const _NewTeacherData({
    required this.name,
    required this.email,
    required this.phone,
    required this.employeeId,
    required this.password,
    required this.cls,
    required this.classIds,
    required this.subjects,
  });

  final String name;
  final String email;
  final String phone;
  final String employeeId;
  final String password;
  final AdminClass cls; // Class teacher ची class
  final List<String> classIds;
  final List<String> subjects;
}

class _AddTeacherDialog extends StatefulWidget {
  const _AddTeacherDialog({
    required this.classes,
    required this.existingEmails,
  });

  final List<AdminClass> classes;
  final Set<String> existingEmails;

  @override
  State<_AddTeacherDialog> createState() => _AddTeacherDialogState();
}

class _AddTeacherDialogState extends State<_AddTeacherDialog> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _employeeId = TextEditingController();
  final _password = TextEditingController();

  String? _classId; // Class teacher ची class
  final Set<String> _classIds = {};
  bool _classMissing = false;
  bool _hide = true;
  final Set<String> _subjects = {};

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _employeeId.dispose();
    _password.dispose();
    super.dispose();
  }

  void _submit() {
    final okForm = _form.currentState!.validate();
    final okClass = _classId != null;
    setState(() => _classMissing = !okClass);
    if (!okForm || !okClass) return;

    Navigator.pop(
      context,
      _NewTeacherData(
        name: _name.text.trim(),
        email: _email.text.trim().toLowerCase(),
        phone: _phone.text.trim(),
        employeeId: _employeeId.text.trim(),
        password: _password.text,
        cls: widget.classes.firstWhere((c) => c.id == _classId),
        classIds: _classIds.toList()..sort(),
        subjects: _subjects.toList()..sort(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selectedClass = _classId == null
        ? null
        : widget.classes.firstWhere((c) => c.id == _classId);
    final replacing = selectedClass != null &&
        selectedClass.teacherName.trim().isNotEmpty;

    return AlertDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      title: const Text('Add teacher'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                dialogField(_name, 'Teacher name *', required: true),
                dialogField(
                  _email,
                  'Email *',
                  keyboard: TextInputType.emailAddress,
                  hint: 'Teacher will login with this email',
                  validator: (v) {
                    final x = (v ?? '').trim().toLowerCase();
                    if (x.isEmpty) return 'Required';
                    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(x)) {
                      return 'Enter a valid email';
                    }
                    if (widget.existingEmails.contains(x)) {
                      return 'A teacher with this email already exists';
                    }
                    return null;
                  },
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: TextFormField(
                    controller: _password,
                    obscureText: _hide,
                    decoration: InputDecoration(
                      labelText: 'Temporary password * (min 6 characters)',
                      suffixIcon: IconButton(
                        icon: Icon(_hide
                            ? Icons.visibility_off_rounded
                            : Icons.visibility_rounded),
                        onPressed: () => setState(() => _hide = !_hide),
                      ),
                    ),
                    validator: (v) => (v ?? '').length < 6
                        ? 'Minimum 6 characters'
                        : null,
                  ),
                ),
                dialogField(_phone, 'Phone', keyboard: TextInputType.phone),
                dialogField(_employeeId, 'Employee ID'),
                _ClassPicker(
                  classes: widget.classes,
                  selected: _classIds,
                  primary: _classId,
                  onChanged: (v) => setState(() {
                    _classId = v;
                    _classMissing = false;
                  }),
                ),
                if (_classMissing)
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text('Please select at least one class',
                        style: TextStyle(fontSize: 12, color: AdminColors.red)),
                  ),
                if (replacing)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      '${selectedClass!.className} already has '
                          '${selectedClass.teacherName}. The new teacher will '
                          'be shown as the class teacher.',
                      style: const TextStyle(
                          fontSize: 11.5, color: AdminColors.orange),
                    ),
                  ),
                const SizedBox(height: 14),
                const Text('Assigned subjects',
                    style: TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final subject in kSubjects)
                      SizedBox(
                        width: 190,
                        child: CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          title: Text(subject,
                              style: const TextStyle(fontSize: 13)),
                          value: _subjects.contains(subject),
                          onChanged: (checked) => setState(() {
                            if (checked == true) {
                              _subjects.add(subject);
                            } else {
                              _subjects.remove(subject);
                            }
                          }),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                const Text(
                  'The teacher can login in the Teacher app only with the '
                      'email added here.',
                  style: TextStyle(fontSize: 11, color: AdminColors.muted),
                ),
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
          child: const Text('Add teacher'),
        ),
      ],
    );
  }
}