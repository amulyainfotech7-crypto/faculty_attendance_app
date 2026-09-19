import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/api_service.dart';
import 'login_screen.dart';

class FacultyDashboard extends StatefulWidget {
  const FacultyDashboard({super.key});

  @override
  State<FacultyDashboard> createState() => _FacultyDashboardState();
}

class _FacultyDashboardState extends State<FacultyDashboard> {
  List<String> departments = [];
  List<String> semesters = [];
  List<Map<String, dynamic>> facultyWorkload = [];
  List<Map<String, dynamic>> subjects = [];
  List<Map<String, dynamic>> students = [];

  String? selectedDepartment;
  String? selectedSemester;
  Map<String, dynamic>? selectedSubject;
  String? selectedSection;

  // ======================================================
  // PRACTICAL MARKS MODULE STATE
  // Kept separate from attendance state so existing
  // attendance behaviour remains untouched.
  // ======================================================
  List<String> practicalSemesters = [];
  List<Map<String, dynamic>> practicalSubjects = [];
  List<Map<String, dynamic>> practicalStudents = [];

  String? selectedPracticalDepartment;
  String? selectedPracticalSemester;
  Map<String, dynamic>? selectedPracticalSubject;
  String? selectedPracticalSection;
  String? selectedPracticalNumber;

  bool practicalSubjectsLoading = false;
  bool practicalStudentsLoading = false;
  bool practicalMarksLoading = false;

  // Editable practical component controllers.
  final Map<String, Map<String, TextEditingController>>
      practicalMarkControllers = {};

  Map<String, double> practicalAttendanceMarks = {};

  Map<String, bool> attendance = {};
  DateTime selectedDate = DateTime.now();

  bool isSaving = false;
  bool attendanceLocked = false;

  // Prevent old asynchronous lock responses from changing the current screen.
  int _lockCheckVersion = 0;

  // 🔥 ADD THIS
  final ScrollController _scrollController = ScrollController();

  // Dashboard menu → attendance section target.
  final GlobalKey _attendanceSectionKey = GlobalKey();

  // Attendance is a separate module. It is hidden on the dashboard
  // until the faculty explicitly selects "Take Attendance".
  bool _showAttendanceSection = false;

  // Dashboard navigation:
  // null = Home dashboard, otherwise the selected module is shown alone.
  String? _selectedModule;

  //////////////////////////////////////////////////////
  /// INIT (🔥 FIXED FOR MOBILE TIMING)
  //////////////////////////////////////////////////////

  @override
  void initState() {
    super.initState();

    // Load departments without blocking UI
    Future.microtask(() => loadDepartments());
  }

  @override
  void dispose() {
    _lockCheckVersion++;
    _disposePracticalControllers();
    _scrollController.dispose();
    super.dispose();
  }
  //////////////////////////////////////////////////////
  /// LOAD DATA (🔥 HARDENED)
  //////////////////////////////////////////////////////

  //////////////////////////////////////////////////////
  /// LOAD DEPARTMENTS
//////////////////////////////////////////////////////

  Future<void> loadDepartments() async {
    try {
      // Load ONLY the workload assigned to the logged-in faculty.
      final workload = await ApiService.getFacultyWorkload();

      if (!mounted) return;

      final cleanWorkload = workload
          .where((item) {
            final dept = item["department"]?.toString().trim() ?? "";
            final sem = item["semester"]?.toString().trim() ?? "";
            return dept.isNotEmpty && sem.isNotEmpty;
          })
          .map((item) => {
                "department": item["department"].toString().trim(),
                "semester": item["semester"].toString().trim(),
              })
          .toList();

      final facultyDepartments = cleanWorkload
          .map((item) => item["department"].toString())
          .toSet()
          .toList()
        ..sort();

      setState(() {
        facultyWorkload = cleanWorkload;
        departments = facultyDepartments;
        selectedDepartment = null;
        selectedSemester = null;
        semesters.clear();
        subjects.clear();
        students.clear();
        selectedSubject = null;
        selectedSection = null;
        attendance.clear();
        attendanceLocked = false;
      });

      print(
        "📚 FACULTY WORKLOAD → "
        "Faculty=${ApiService.currentFacultyId} | "
        "Workload=$facultyWorkload",
      );

      if (cleanWorkload.isEmpty) {
        showMsg("No workload assigned to this faculty");
      }
    } catch (e) {
      print("loadDepartments error: $e");
      if (mounted) {
        showMsg("Failed to load faculty workload");
      }
    }
  }

//////////////////////////////////////////////////////
  /// LOAD SEMESTERS
//////////////////////////////////////////////////////

  Future<void> loadSemesters() async {
    final dept = selectedDepartment?.trim();
    if (dept == null || dept.isEmpty) return;

    try {
      // Do NOT call the unrestricted /semesters endpoint here.
      // Semesters are taken only from this faculty's workload.
      final facultySemesters = facultyWorkload
          .where((item) =>
              item["department"]?.toString().trim().toLowerCase() ==
              dept.toLowerCase())
          .map((item) => item["semester"]?.toString().trim() ?? "")
          .where((sem) => sem.isNotEmpty)
          .toSet()
          .toList()
        ..sort();

      if (!mounted) return;

      setState(() {
        semesters = facultySemesters;
        selectedSemester = null;
        subjects.clear();
        students.clear();
        selectedSubject = null;
        selectedSection = null;
        attendance.clear();
        attendanceLocked = false;
      });

      print(
        "📚 FACULTY SEMESTERS → "
        "Department=$dept | Semesters=$facultySemesters",
      );

      if (facultySemesters.isEmpty) {
        showMsg("No semester assigned for this department");
      }
    } catch (e) {
      print("loadSemesters error: $e");
      if (mounted) {
        showMsg("Failed to load semesters");
      }
    }
  }

  //////////////////////////////////////////////////////
  /// LOAD SUBJECTS BY DATE
  //////////////////////////////////////////////////////

  Future<void> loadSubjectsByDate() async {
    final dept = selectedDepartment;
    final sem = selectedSemester;

    if (dept == null || sem == null) {
      showMsg("Please select department and semester");
      return;
    }

    try {
      final dateStr = DateFormat('yyyy-MM-dd').format(selectedDate);

      final data = await ApiService.getSubjectsByDate(
        department: dept,
        semester: sem,
        date: dateStr,
      );

      if (!mounted) return;

      setState(() {
        subjects = data;
        selectedSubject = null;
        selectedSection = null;
        students.clear();
        attendance.clear();
        attendanceLocked = false;
      });

      if (data.isEmpty) {
        showMsg("No subjects found for selected date");
      }
    } catch (e) {
      print("loadSubjectsByDate error: $e");
      showMsg("Failed to load subjects");
    }
  }

  //////////////////////////////////////////////////////
  /// LOAD STUDENTS (UPDATED - NO AUTO SCROLL)
  //////////////////////////////////////////////////////

  Future<void> loadStudents() async {
    final dept = selectedDepartment?.trim();
    final sem = selectedSemester?.trim();
    final sec = selectedSection?.trim();
    final subjectId = selectedSubject?["subject_id"]?.toString().trim();

    final dateStr = DateFormat('yyyy-MM-dd').format(selectedDate);

    if (dept == null ||
        dept.isEmpty ||
        sem == null ||
        sem.isEmpty ||
        sec == null ||
        sec.isEmpty ||
        subjectId == null ||
        subjectId.isEmpty) {
      print(
        "⚠️ LOAD STUDENTS SKIPPED → "
        "missing department/semester/section/subject",
      );
      return;
    }

    try {
      // ------------------------------------------------
      // 1. Load the students for this exact class.
      // ------------------------------------------------
      final data = await ApiService.getStudents(
        department: dept,
        semester: sem,
        section: sec,
      );

      if (!mounted) return;

      // ------------------------------------------------
      // 2. Ignore an old response if the user changed
      //    department/semester/section/subject/date.
      // ------------------------------------------------
      if (selectedDepartment?.trim() != dept ||
          selectedSemester?.trim() != sem ||
          selectedSection?.trim() != sec ||
          selectedSubject?["subject_id"]?.toString().trim() != subjectId ||
          DateFormat('yyyy-MM-dd').format(selectedDate) != dateStr) {
        print("⚠️ OLD STUDENT RESPONSE IGNORED");
        return;
      }

      // ------------------------------------------------
      // 3. Safe default: everyone is Present.
      //    Saved attendance below will replace this.
      // ------------------------------------------------
      final loadedAttendance = <String, bool>{
        for (final student in data) student["sbrn"].toString().trim(): true,
      };

      // ------------------------------------------------
      // 4. Load attendance already saved for this
      //    subject/month/year.
      //
      //    IMPORTANT:
      //    We filter again by exact date + section,
      //    because the API returns the month's rows.
      // ------------------------------------------------
      try {
        final savedRows = await ApiService.getAttendance(
          department: dept,
          semester: sem,
          month: selectedDate.month,
          year: selectedDate.year,
          subject: subjectId,
        );

        for (final row in savedRows) {
          final rowDate = row["class_date"]?.toString().trim() ?? "";

          final rowSection =
              row["section"]?.toString().trim().toLowerCase() ?? "";

          final studentId = row["sbrn"]?.toString().trim() ?? "";

          if (rowDate == dateStr &&
              rowSection == sec.toLowerCase() &&
              loadedAttendance.containsKey(studentId)) {
            final attended = row["attended"];

            final present = attended == true ||
                attended == 1 ||
                attended?.toString().trim() == "1" ||
                attended?.toString().trim().toLowerCase() == "true";

            loadedAttendance[studentId] = present;
          }
        }

        print(
          "📥 SAVED ATTENDANCE APPLIED → "
          "Date=$dateStr | "
          "Section=$sec | "
          "Subject=$subjectId | "
          "Rows=${savedRows.length}",
        );
      } catch (e) {
        // The lock check below is still authoritative.
        // Do not prevent the class from opening because
        // the historical attendance GET failed.
        print(
          "⚠️ getAttendance load error: $e",
        );
      }

      if (!mounted) return;

      // ------------------------------------------------
      // 5. Put students + saved Present/Absent state
      //    into the UI.
      // ------------------------------------------------
      setState(() {
        students = data;
        attendance = loadedAttendance;
      });

      // ------------------------------------------------
      // 6. Server is the final authority for locking.
      // ------------------------------------------------
      await checkAttendanceLock();
    } catch (e) {
      print(
        "❌ loadStudents error: $e",
      );

      if (mounted) {
        showMsg(
          "Failed to load students",
        );
      }
    }
  }
  //////////////////////////////////////////////////////
  /// CHECK LOCK
  //////////////////////////////////////////////////////

  Future<void> checkAttendanceLock() async {
    final dept = selectedDepartment?.trim();
    final sem = selectedSemester?.trim();
    final sec = selectedSection?.trim();
    final subj = selectedSubject;

    if (dept == null ||
        dept.isEmpty ||
        sem == null ||
        sem.isEmpty ||
        sec == null ||
        sec.isEmpty ||
        subj == null) {
      return;
    }

    final dateStr = DateFormat('yyyy-MM-dd').format(selectedDate);

    final subjectId = subj["subject_id"]?.toString().trim() ?? "";

    if (subjectId.isEmpty) {
      print(
        "⚠️ LOCK CHECK SKIPPED → Empty subject ID",
      );
      return;
    }

    // Every lock request gets a new version.
    // An old HTTP response is never allowed to lock/unlock
    // a newly selected subject.
    final requestVersion = ++_lockCheckVersion;

    print("==================================================");
    print("🔍 LOCK CHECK START");
    print("🔍 Request    : $requestVersion");
    print("🔍 Department : $dept");
    print("🔍 Semester   : $sem");
    print("🔍 Section    : $sec");
    print("🔍 Subject ID : $subjectId");
    print("🔍 Date       : $dateStr");
    print("==================================================");

    try {
      final exists = await ApiService.isAttendanceMarked(
        department: dept,
        semester: sem,
        section: sec,
        subject: subjectId,
        date: dateStr,
      );

      print("==================================================");
      print("🔍 LOCK CHECK RESPONSE");
      print("🔍 Request    : $requestVersion");
      print("🔍 Department : $dept");
      print("🔍 Semester   : $sem");
      print("🔍 Section    : $sec");
      print("🔍 Subject ID : $subjectId");
      print("🔍 Date       : $dateStr");
      print("🔍 EXISTS     : $exists");
      print("==================================================");

      if (!mounted) return;

      final currentSubjectId =
          selectedSubject?["subject_id"]?.toString().trim();

      final currentDateStr = DateFormat('yyyy-MM-dd').format(selectedDate);

      // Ignore a response for an older screen selection.
      if (requestVersion != _lockCheckVersion ||
          selectedDepartment?.trim() != dept ||
          selectedSemester?.trim() != sem ||
          selectedSection?.trim() != sec ||
          currentSubjectId != subjectId ||
          currentDateStr != dateStr) {
        print(
          "⚠️ OLD LOCK RESPONSE IGNORED",
        );
        print(
          "⚠️ Request=$requestVersion | "
          "Current=$_lockCheckVersion",
        );
        return;
      }

      setState(() {
        attendanceLocked = exists;
      });

      if (exists) {
        print(
          "🔒 ATTENDANCE LOCKED → "
          "$dateStr | $sec | $subjectId",
        );
      } else {
        print(
          "✏️ ATTENDANCE OPEN → "
          "$dateStr | $sec | $subjectId",
        );
      }
    } catch (e) {
      print(
        "❌ checkAttendanceLock error: $e",
      );

      if (!mounted) return;

      // Only clear the state belonging to this request.
      if (requestVersion == _lockCheckVersion) {
        setState(() {
          attendanceLocked = false;
        });
      }
    }
  }

  Future<bool> confirmSubmit() async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text("Confirm Attendance"),
            content: const Text("Are you sure you want to submit attendance?"),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text("Cancel"),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text("Submit"),
              ),
            ],
          ),
        ) ??
        false;
  }

  //////////////////////////////////////////////////////
  /// SAVE ATTENDANCE (WITH CONFIRM POPUP)
  //////////////////////////////////////////////////////

  Future<void> submitAttendance() async {
    // ------------------------------------------------
    // 1. Local lock protection.
    // ------------------------------------------------
    if (attendanceLocked) {
      showMsg(
        "Attendance already marked",
      );
      return;
    }

    // ------------------------------------------------
    // 2. Validate class selection.
    // ------------------------------------------------
    if (selectedSubject == null || selectedSection == null) {
      showMsg(
        "Please select subject and section",
      );
      return;
    }

    // ------------------------------------------------
    // 3. Validate student list.
    // ------------------------------------------------
    if (students.isEmpty) {
      showMsg(
        "No students found for this class",
      );
      return;
    }

    // ------------------------------------------------
    // 4. FINAL SERVER LOCK CHECK.
    //
    // This catches the case where another device/faculty
    // marked the same class after this screen was opened.
    // ------------------------------------------------
    await checkAttendanceLock();

    if (!mounted || attendanceLocked) {
      return;
    }

    // ------------------------------------------------
    // 5. Confirmation.
    // ------------------------------------------------
    final confirm = await confirmSubmit();

    if (!confirm) {
      return;
    }

    if (!mounted) return;

    setState(() {
      isSaving = true;
    });

    try {
      final dateStr = DateFormat('yyyy-MM-dd').format(selectedDate);

      // ------------------------------------------------
      // 6. Build final attendance payload.
      // ------------------------------------------------
      final attendanceList = attendance.entries
          .map(
            (entry) => {
              "sbrn": entry.key,
              "present": entry.value,
            },
          )
          .toList();

      print("==================================================");
      print("📤 MARK ATTENDANCE");
      print("📤 Department : $selectedDepartment");
      print("📤 Semester   : $selectedSemester");
      print("📤 Section    : $selectedSection");
      print(
        "📤 Subject ID : "
        "${selectedSubject!["subject_id"]}",
      );
      print("📤 Date       : $dateStr");
      print(
        "📤 Students   : ${attendanceList.length}",
      );
      print("==================================================");

      // ------------------------------------------------
      // 7. Save to backend.
      // ------------------------------------------------
      final response = await ApiService.markAttendance(
        department: selectedDepartment!,
        semester: selectedSemester!,
        section: selectedSection!,
        subject: selectedSubject!["subject_id"].toString(),
        date: dateStr,
        attendanceList: attendanceList,
      );

      if (!mounted) return;

      setState(() {
        isSaving = false;
      });

      final status = (response["status"] ?? "").toString().trim().toLowerCase();

      // ------------------------------------------------
      // 8. SUCCESS → immediately lock this screen.
      // ------------------------------------------------
      if (status == "saved") {
        setState(() {
          attendanceLocked = true;
        });

        showMsg(
          "Attendance saved successfully",
          success: true,
        );

        return;
      }

      // ------------------------------------------------
      // 9. SERVER PERMANENT LOCK.
      // ------------------------------------------------
      if (status == "already_marked") {
        setState(() {
          attendanceLocked = true;
        });

        showMsg(
          "Attendance already marked",
        );

        return;
      }

      // ------------------------------------------------
      // 10. No period.
      // ------------------------------------------------
      if (status == "no_period") {
        showMsg(
          "No period today",
        );
        return;
      }

      // ------------------------------------------------
      // 11. Any other backend response.
      // ------------------------------------------------
      showMsg(
        response["message"]?.toString() ?? "Failed to save attendance",
      );
    } catch (e) {
      if (!mounted) return;

      setState(() {
        isSaving = false;
      });

      showMsg(
        "Error: $e",
      );
    }
  }
  //////////////////////////////////////////////////////
  /// LOGOUT
  //////////////////////////////////////////////////////

  Future<void> logout() async {
    await ApiService.logout();
    if (!mounted) return;

    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  //////////////////////////////////////////////////////
  /// SNACKBAR
  //////////////////////////////////////////////////////

  void showMsg(String msg, {bool success = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: success ? Colors.green : Colors.red,
      ),
    );
  }

  //////////////////////////////////////////////////////
  /// UI
  //////////////////////////////////////////////////////

  @override
  Widget build(BuildContext context) {
    final subjectType =
        (selectedSubject?["type"] ?? "").toString().toLowerCase().trim();

    final isTheory = subjectType == "th" || subjectType == "theory";

    final isPractical =
        subjectType.contains("lab") || subjectType.contains("practical");

    return PopScope(
      // If a module is open, we handle the back action ourselves.
      // If we are already on Home, Android is allowed to exit normally.
      canPop: _selectedModule == null,

      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;

        // Android Back / gesture while inside a module
        if (_selectedModule != null) {
          _goHome();
        }
      },

      child: Scaffold(
        backgroundColor: const Color(0xFFF7F5FC),
        appBar: AppBar(
          elevation: 0,
          backgroundColor: const Color(0xFF2196F3),
          foregroundColor: Colors.white,
          title: Text(
            _selectedModule == null ? "Faculty Dashboard" : _selectedModule!,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 20,
            ),
          ),
          actions: [
            IconButton(
              tooltip: "Logout",
              icon: const Icon(Icons.logout_rounded),
              onPressed: logout,
            ),
          ],
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            controller: _scrollController,
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 28),
            child: _selectedModule == null
                ? _buildHomeDashboard()
                : _buildSelectedModule(
                    module: _selectedModule!,
                    isTheory: isTheory,
                    isPractical: isPractical,
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildHomeDashboard() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildDashboardMenu(),
      ],
    );
  }

  Widget _buildSelectedModule({
    required String module,
    required bool isTheory,
    required bool isPractical,
  }) {
    // Attendance is the first real module. Its existing implementation
    // remains exactly the same, but is displayed as a separate page.
    if (module == "Take Attendance") {
      return _buildAttendanceModule(
        isTheory: isTheory,
        isPractical: isPractical,
      );
    }

    if (module == "Practical Marks") {
      return _buildPracticalMarksModule();
    }

    // Other modules are intentionally represented as module pages for now.
    // Their actual functionality will be implemented one module at a time.
    return _buildComingSoonModulePage(module);
  }

  // ======================================================
  // PRACTICAL MARKS MODULE
  // STEP 3: Selection UI + dynamic marks-entry fields.
  // Saving is intentionally not implemented in this step.
  // ======================================================

  List<String> _practicalSemestersForDepartment(String department) {
    final cleanDept = department.trim().toLowerCase();

    return facultyWorkload
        .where((item) =>
            item["department"]?.toString().trim().toLowerCase() == cleanDept)
        .map((item) => item["semester"]?.toString().trim() ?? "")
        .where((semester) => semester.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
  }

  Future<void> _loadPracticalSubjects() async {
    final dept = selectedPracticalDepartment?.trim();
    final sem = selectedPracticalSemester?.trim();

    if (dept == null || dept.isEmpty || sem == null || sem.isEmpty) {
      return;
    }

    setState(() {
      practicalSubjectsLoading = true;
      practicalSubjects.clear();
      selectedPracticalSubject = null;
      selectedPracticalSection = null;
      practicalStudents.clear();
      selectedPracticalNumber = null;
      practicalAttendanceMarks.clear();
    });

    _disposePracticalControllers();

    try {
      final data = await ApiService.getPracticalSubjects(
        department: dept,
        semester: sem,
      );

      if (!mounted) return;

      if (selectedPracticalDepartment?.trim() != dept ||
          selectedPracticalSemester?.trim() != sem) {
        return;
      }

      setState(() {
        practicalSubjects = data;
        practicalSubjectsLoading = false;
      });

      if (data.isEmpty) {
        showMsg("No practical subjects found for selected semester");
      }
    } catch (e) {
      if (!mounted) return;

      setState(() {
        practicalSubjectsLoading = false;
      });

      showMsg("Failed to load practical subjects");
      print("_loadPracticalSubjects error: $e");
    }
  }

  Future<void> _loadPracticalStudents() async {
    final dept = selectedPracticalDepartment?.trim();
    final sem = selectedPracticalSemester?.trim();
    final section = selectedPracticalSection?.trim();

    if (dept == null ||
        dept.isEmpty ||
        sem == null ||
        sem.isEmpty ||
        section == null ||
        section.isEmpty) {
      return;
    }

    setState(() {
      practicalStudentsLoading = true;
      practicalStudents.clear();
      practicalAttendanceMarks.clear();
    });

    _disposePracticalControllers();

    try {
      final data = await ApiService.getStudents(
        department: dept,
        semester: sem,
        section: section,
      );

      if (!mounted) return;

      if (selectedPracticalDepartment?.trim() != dept ||
          selectedPracticalSemester?.trim() != sem ||
          selectedPracticalSection?.trim() != section) {
        return;
      }

      final cleanStudents = <Map<String, dynamic>>[];

      for (final item in data) {
        final sbrn = item["sbrn"]?.toString().trim() ?? "";
        if (sbrn.isEmpty) continue;
        cleanStudents.add(Map<String, dynamic>.from(item));
      }

      _createPracticalControllers(cleanStudents);

      setState(() {
        practicalStudents = cleanStudents;
        practicalStudentsLoading = false;
      });

      // Load the currently selected practical from the database.
      if (selectedPracticalNumber != null &&
          selectedPracticalNumber!.trim().isNotEmpty) {
        await _loadPracticalMarks();
      }
    } catch (e) {
      if (!mounted) return;

      setState(() {
        practicalStudentsLoading = false;
      });

      showMsg("Failed to load practical students");
      print("_loadPracticalStudents error: $e");
    }
  }

  Future<void> _loadPracticalMarks() async {
    final dept = selectedPracticalDepartment?.trim();
    final sem = selectedPracticalSemester?.trim();
    final subjectId =
        selectedPracticalSubject?["subject_id"]?.toString().trim();
    final section = selectedPracticalSection?.trim();
    final practicalNumber = selectedPracticalNumber?.trim();

    if (dept == null ||
        dept.isEmpty ||
        sem == null ||
        sem.isEmpty ||
        subjectId == null ||
        subjectId.isEmpty ||
        section == null ||
        section.isEmpty ||
        practicalNumber == null ||
        practicalNumber.isEmpty) {
      return;
    }

    // Clear the previous practical immediately so marks from Practical N
    // can never be displayed under another practical while the new DB
    // request is in progress.
    for (final controllers in practicalMarkControllers.values) {
      for (final controller in controllers.values) {
        controller.clear();
      }
    }

    setState(() {
      practicalMarksLoading = true;
      practicalAttendanceMarks.clear();
    });

    try {
      final data = await ApiService.getPracticalMarks(
        department: dept,
        semester: sem,
        subjectId: subjectId,
        section: section,
        practicalNumber: practicalNumber,
      );

      if (!mounted) return;

      if (selectedPracticalDepartment?.trim() != dept ||
          selectedPracticalSemester?.trim() != sem ||
          selectedPracticalSubject?["subject_id"]?.toString().trim() !=
              subjectId ||
          selectedPracticalSection?.trim() != section ||
          selectedPracticalNumber?.trim() != practicalNumber) {
        return;
      }

      if (data == null) {
        setState(() {
          practicalMarksLoading = false;
        });
        showMsg("Unable to load saved practical marks");
        return;
      }

      final rows = data["students"];
      final attendanceMap = <String, double>{};

      if (rows is List) {
        for (final item in rows) {
          if (item is! Map) continue;

          final row = Map<String, dynamic>.from(item);
          final sbrn = row["sbrn"]?.toString().trim() ?? "";
          if (sbrn.isEmpty) continue;

          final controllers = practicalMarkControllers[sbrn];
          if (controllers == null) continue;

          _setPracticalControllerValue(
            controllers["performance"],
            row["performance"],
          );
          _setPracticalControllerValue(
            controllers["report"],
            row["report"],
          );
          _setPracticalControllerValue(
            controllers["viva"],
            row["viva"],
          );

          final attendance = double.tryParse(
            row["attendance"]?.toString() ?? "",
          );
          if (attendance != null) {
            attendanceMap[sbrn] = attendance;
          }
        }
      }

      setState(() {
        practicalAttendanceMarks = attendanceMap;
        practicalMarksLoading = false;
      });

      print(
        "📥 PRACTICAL MARKS APPLIED → "
        "Subject=$subjectId | Section=$section | "
        "Practical=$practicalNumber | Rows=${rows is List ? rows.length : 0}",
      );
    } catch (e) {
      if (!mounted) return;

      setState(() {
        practicalMarksLoading = false;
      });

      showMsg("Failed to load saved practical marks");
      print("_loadPracticalMarks error: $e");
    }
  }

  void _setPracticalControllerValue(
    TextEditingController? controller,
    dynamic value,
  ) {
    if (controller == null) return;

    // Null means there is no saved value. Keep the field blank so the
    // placeholder 0 remains visible without marking the cell green.
    if (value == null || value.toString().trim().isEmpty) {
      controller.text = "";
      return;
    }

    controller.text = value.toString();
  }

  Future<void> _savePracticalMarks() async {
    final dept = selectedPracticalDepartment?.trim();
    final sem = selectedPracticalSemester?.trim();
    final subjectId =
        selectedPracticalSubject?["subject_id"]?.toString().trim();
    final section = selectedPracticalSection?.trim();
    final practicalNumber = selectedPracticalNumber?.trim();

    if (dept == null ||
        dept.isEmpty ||
        sem == null ||
        sem.isEmpty ||
        subjectId == null ||
        subjectId.isEmpty ||
        section == null ||
        section.isEmpty ||
        practicalNumber == null ||
        practicalNumber.isEmpty) {
      showMsg("Please select all practical details first");
      return;
    }

    final scheme = ApiService.getPracticalScheme(sem);
    final limits = <String, double>{
      "performance": (scheme["performance_max"] as num).toDouble(),
      "report": (scheme["report_max"] as num).toDouble(),
      "viva": (scheme["viva_max"] as num).toDouble(),
    };

    final records = <Map<String, dynamic>>[];

    for (final student in practicalStudents) {
      final sbrn = student["sbrn"]?.toString().trim() ?? "";
      if (sbrn.isEmpty) continue;

      final controllers = practicalMarkControllers[sbrn];
      if (controllers == null) continue;

      final row = <String, dynamic>{"sbrn": sbrn};

      for (final component in const ["performance", "report", "viva"]) {
        final text = controllers[component]?.text.trim() ?? "";

        if (text.isEmpty) {
          // Null tells the backend to remove an existing saved value.
          row[component] = null;
          continue;
        }

        final value = double.tryParse(text);
        if (value == null || !value.isFinite || value < 0) {
          showMsg("Invalid $component marks for $sbrn");
          return;
        }

        if (value > limits[component]!) {
          showMsg(
            "${component[0].toUpperCase()}${component.substring(1)} "
            "marks cannot exceed ${limits[component]!.toStringAsFixed(0)} "
            "for $sbrn",
          );
          return;
        }

        if (value != value.roundToDouble()) {
          showMsg("$component marks must be a whole number for $sbrn");
          return;
        }

        row[component] = value.toInt();
      }

      records.add(row);
    }

    setState(() {
      practicalMarksLoading = true;
    });

    try {
      final result = await ApiService.savePracticalMarks(
        department: dept,
        semester: sem,
        subjectId: subjectId,
        section: section,
        practicalNumber: practicalNumber,
        students: records,
      );

      if (!mounted) return;

      final status = result["http_status"] as int? ?? 0;
      final body = result["body"];
      final bodyMap =
          body is Map ? Map<String, dynamic>.from(body) : <String, dynamic>{};

      if (status == 200 && bodyMap["status"] == "success") {
        setState(() {
          practicalMarksLoading = false;
        });

        // Re-read from DB so the screen reflects exactly what the server
        // accepted, including automatic attendance and cleared values.
        await _loadPracticalMarks();
        if (!mounted) return;
        showMsg("Practical marks saved successfully");
        return;
      }

      setState(() {
        practicalMarksLoading = false;
      });

      final message = bodyMap["detail"]?.toString() ??
          bodyMap["message"]?.toString() ??
          "Failed to save practical marks";
      showMsg(message);
    } catch (e) {
      if (!mounted) return;

      setState(() {
        practicalMarksLoading = false;
      });

      showMsg("Failed to save practical marks");
      print("_savePracticalMarks error: $e");
    }
  }

  void _disposePracticalControllers() {
    for (final componentMap in practicalMarkControllers.values) {
      for (final controller in componentMap.values) {
        controller.dispose();
      }
    }

    practicalMarkControllers.clear();
  }

  void _createPracticalControllers(List<Map<String, dynamic>> studentList) {
    _disposePracticalControllers();

    for (final student in studentList) {
      final sbrn = student["sbrn"]?.toString().trim() ?? "";
      if (sbrn.isEmpty) continue;

      practicalMarkControllers[sbrn] = {
        "performance": TextEditingController(),
        "report": TextEditingController(),
        "viva": TextEditingController(),
      };
    }
  }

  Map<String, dynamic> _currentPracticalScheme() {
    return ApiService.getPracticalScheme(
      selectedPracticalSemester ?? "",
    );
  }

  double _practicalMarkValue(String sbrn, String component) {
    final controller = practicalMarkControllers[sbrn]?[component];
    return double.tryParse(controller?.text.trim() ?? "") ?? 0.0;
  }

  double _practicalTotal(String sbrn) {
    final scheme = _currentPracticalScheme();

    final performance = _practicalMarkValue(sbrn, "performance");
    final report = _practicalMarkValue(sbrn, "report");
    final viva = _practicalMarkValue(sbrn, "viva");
    final attendance = scheme["has_attendance"] == true
        ? (practicalAttendanceMarks[sbrn] ?? 0.0)
        : 0.0;

    return performance + report + viva + attendance;
  }

  bool _isValidPracticalMark(String sbrn, String component, double maxMarks) {
    final value = _practicalMarkValue(sbrn, component);
    return value >= 0 && value <= maxMarks;
  }

  Widget _buildPracticalMarksModule() {
    final scheme = _currentPracticalScheme();
    final schemeName = scheme["scheme"]?.toString() ?? "";
    final hasAttendance = scheme["has_attendance"] == true;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildHomeLink("Practical Marks"),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Colors.deepPurple.shade800,
                Colors.deepPurple.shade500,
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                color: Colors.deepPurple.withValues(alpha: 0.18),
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 62,
                height: 62,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.science_rounded,
                  color: Colors.white,
                  size: 34,
                ),
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "Practical Marks",
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      "Select class and enter practical components",
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.deepPurple.shade100),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "Class Selection",
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              buildDropdown(
                label: "Department",
                value: selectedPracticalDepartment,
                items: departments,
                onChanged: (value) async {
                  _disposePracticalControllers();

                  setState(() {
                    selectedPracticalDepartment = value;
                    selectedPracticalSemester = null;
                    practicalSemesters = value == null
                        ? []
                        : _practicalSemestersForDepartment(value);
                    selectedPracticalSubject = null;
                    selectedPracticalSection = null;
                    selectedPracticalNumber = null;
                    practicalSubjects.clear();
                    practicalStudents.clear();
                    practicalAttendanceMarks.clear();
                  });
                },
              ),
              buildDropdown(
                label: "Semester",
                value: selectedPracticalSemester,
                items: practicalSemesters,
                onChanged: (value) async {
                  setState(() {
                    selectedPracticalSemester = value;
                    selectedPracticalSubject = null;
                    selectedPracticalSection = null;
                    selectedPracticalNumber = null;
                    practicalSubjects.clear();
                    practicalStudents.clear();
                    practicalAttendanceMarks.clear();
                  });

                  _disposePracticalControllers();

                  if (value != null) {
                    await _loadPracticalSubjects();
                  }
                },
              ),
              DropdownButtonFormField<Map<String, dynamic>>(
                initialValue: selectedPracticalSubject,
                decoration: InputDecoration(
                  labelText: "Practical Subject",
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                items: practicalSubjects
                    .map(
                      (item) => DropdownMenuItem<Map<String, dynamic>>(
                        value: item,
                        child: Text(
                          "${item["subject_name"] ?? item["subject_id"]} "
                          "(${item["subject_id"]})",
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: practicalSubjectsLoading
                    ? null
                    : (value) {
                        _disposePracticalControllers();
                        setState(() {
                          selectedPracticalSubject = value;
                          selectedPracticalSection = null;
                          selectedPracticalNumber = null;
                          practicalStudents.clear();
                          practicalAttendanceMarks.clear();
                        });
                      },
              ),
              const SizedBox(height: 12),
              if (selectedPracticalSubject != null)
                _buildPracticalSectionSelector(),
              if (selectedPracticalSection != null)
                _buildPracticalNumberSelector(),
            ],
          ),
        ),
        if (practicalSubjectsLoading)
          const Padding(
            padding: EdgeInsets.all(18),
            child: Center(child: CircularProgressIndicator()),
          ),
        if (selectedPracticalSemester != null &&
            selectedPracticalSubject != null &&
            selectedPracticalSection != null &&
            selectedPracticalNumber != null) ...[
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.deepPurple.shade50,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: Colors.deepPurple.shade100),
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _buildPracticalInfoChip("Scheme", schemeName),
                _buildPracticalInfoChip(
                  "Practical",
                  selectedPracticalNumber!,
                ),
                _buildPracticalInfoChip(
                  "Total",
                  "/${scheme["total_max"]}",
                ),
                if (hasAttendance)
                  _buildPracticalInfoChip("Attendance", "Auto /5"),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _buildPracticalMarksTable(scheme),
        ],
      ],
    );
  }

  Widget _buildPracticalSectionSelector() {
    final rawSections = selectedPracticalSubject?["sections"];
    final sections = rawSections is List
        ? rawSections
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toSet()
            .toList()
        : <String>[];

    return Column(
      children: [
        DropdownButtonFormField<String>(
          initialValue: selectedPracticalSection,
          decoration: InputDecoration(
            labelText: "Section",
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          items: sections
              .map(
                (section) => DropdownMenuItem<String>(
                  value: section,
                  child: Text("Section $section"),
                ),
              )
              .toList(),
          onChanged: (value) async {
            _disposePracticalControllers();
            setState(() {
              selectedPracticalSection = value;
              selectedPracticalNumber = value == null ? null : "Practical 1";
              practicalStudents.clear();
              practicalAttendanceMarks.clear();
            });

            if (value != null) {
              await _loadPracticalStudents();
            }
          },
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _buildPracticalNumberSelector() {
    final practicalNumbers = ApiService.getPracticalNumbers();

    return DropdownButtonFormField<String>(
      initialValue: selectedPracticalNumber,
      decoration: InputDecoration(
        labelText: "Practical Number",
        helperText: "Select Practical 1 to Practical 15",
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      items: practicalNumbers
          .map(
            (number) => DropdownMenuItem<String>(
              value: number,
              child: Text(number),
            ),
          )
          .toList(),
      onChanged: (value) async {
        setState(() {
          selectedPracticalNumber = value;
        });

        if (value != null && practicalStudents.isNotEmpty) {
          await _loadPracticalMarks();
        }
      },
    );
  }

  Widget _buildPracticalInfoChip(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.deepPurple.shade100),
      ),
      child: RichText(
        text: TextSpan(
          style: const TextStyle(fontSize: 12),
          children: [
            TextSpan(
              text: "$label: ",
              style: TextStyle(
                color: Colors.grey.shade700,
                fontWeight: FontWeight.w600,
              ),
            ),
            TextSpan(
              text: value,
              style: const TextStyle(
                color: Colors.deepPurple,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPracticalMarksTable(Map<String, dynamic> scheme) {
    if (practicalStudentsLoading) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (practicalStudents.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.deepPurple.shade100),
        ),
        child: const Column(
          children: [
            Icon(Icons.groups_outlined, size: 38, color: Colors.grey),
            SizedBox(height: 8),
            Text(
              "No students found",
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      );
    }

    final hasAttendance = scheme["has_attendance"] == true;
    final performanceMax = (scheme["performance_max"] as num?)?.toDouble() ?? 0;
    final reportMax = (scheme["report_max"] as num?)?.toDouble() ?? 0;
    final vivaMax = (scheme["viva_max"] as num?)?.toDouble() ?? 0;
    final totalMax = (scheme["total_max"] as num?)?.toDouble() ?? 0;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(10, 14, 10, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.deepPurple.shade100),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
            child: Text(
              "${selectedPracticalNumber!} — Marks Entry",
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
            child: Text(
              hasAttendance
                  ? "Performance /$performanceMax • Report /$reportMax • "
                      "Viva /$vivaMax • Attendance /5 • Total /$totalMax"
                  : "Performance /$performanceMax • Report /$reportMax • "
                      "Viva /$vivaMax • Total /$totalMax",
              style: TextStyle(
                color: Colors.grey.shade600,
                fontSize: 12,
              ),
            ),
          ),

          // Horizontal scrolling is intentional: the practical table has
          // scheme-dependent columns and must remain usable on phones.
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              horizontalMargin: 2,
              columnSpacing: 3,
              headingRowHeight: 48,
              dataRowMinHeight: 62,
              dataRowMaxHeight: 72,
              columns: [
                const DataColumn(label: Text("SBRN")),
                const DataColumn(label: Text("Student Name")),
                DataColumn(
                  label: _buildCompactPracticalHeader(
                    "Perf",
                    performanceMax,
                  ),
                ),
                DataColumn(
                  label: _buildCompactPracticalHeader(
                    "Report",
                    reportMax,
                  ),
                ),
                DataColumn(
                  label: _buildCompactPracticalHeader(
                    "Viva",
                    vivaMax,
                  ),
                ),
                if (hasAttendance)
                  DataColumn(
                    label: _buildCompactPracticalHeader(
                      "Att",
                      5,
                    ),
                  ),
                DataColumn(
                  label: _buildCompactPracticalHeader(
                    "Total",
                    totalMax,
                  ),
                ),
              ],
              rows: practicalStudents.map((student) {
                final sbrn = student["sbrn"]?.toString().trim() ?? "";
                final name =
                    student["name"]?.toString().trim().isNotEmpty == true
                        ? student["name"].toString().trim()
                        : student["student_name"]?.toString().trim() ?? "";

                final controllers = practicalMarkControllers[sbrn] ??
                    {
                      "performance": TextEditingController(),
                      "report": TextEditingController(),
                      "viva": TextEditingController(),
                    };

                practicalMarkControllers.putIfAbsent(sbrn, () => controllers);

                return DataRow(
                  cells: [
                    DataCell(
                      SizedBox(
                        width: 68,
                        child: Text(
                          sbrn,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    DataCell(
                      SizedBox(
                        width: 96,
                        child: Text(
                          name.isEmpty ? "Student" : name,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    DataCell(
                      _buildPracticalMarkField(
                        controller: controllers["performance"]!,
                        maxMarks: performanceMax,
                      ),
                    ),
                    DataCell(
                      _buildPracticalMarkField(
                        controller: controllers["report"]!,
                        maxMarks: reportMax,
                      ),
                    ),
                    DataCell(
                      _buildPracticalMarkField(
                        controller: controllers["viva"]!,
                        maxMarks: vivaMax,
                      ),
                    ),
                    if (hasAttendance)
                      DataCell(
                        SizedBox(
                          width: 56,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 3,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.grey.shade100,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: Colors.grey.shade300,
                              ),
                            ),
                            child: Text(
                              (practicalAttendanceMarks[sbrn] ?? 0)
                                  .toStringAsFixed(2),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: Colors.grey,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ),
                      ),
                    DataCell(
                      SizedBox(
                        width: 56,
                        child: ValueListenableBuilder<TextEditingValue>(
                          valueListenable: controllers["performance"]!,
                          builder: (_, __, ___) {
                            return ValueListenableBuilder<TextEditingValue>(
                              valueListenable: controllers["report"]!,
                              builder: (_, __, ___) {
                                return ValueListenableBuilder<TextEditingValue>(
                                  valueListenable: controllers["viva"]!,
                                  builder: (_, __, ___) {
                                    final total = _practicalTotal(sbrn);
                                    final hasTotal = total > 0;

                                    return Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 3,
                                        vertical: 10,
                                      ),
                                      decoration: BoxDecoration(
                                        color: hasTotal
                                            ? Colors.green.shade100
                                            : Colors.white,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: hasTotal
                                              ? Colors.green.shade500
                                              : Colors.grey.shade400,
                                        ),
                                      ),
                                      child: Text(
                                        total.toStringAsFixed(2),
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          color: hasTotal
                                              ? Colors.green.shade900
                                              : Colors.deepPurple,
                                          fontSize: 12,
                                        ),
                                      ),
                                    );
                                  },
                                );
                              },
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                );
              }).toList(),
            ),
          ),

          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: practicalMarksLoading || practicalStudentsLoading
                  ? null
                  : _savePracticalMarks,
              icon: const Icon(Icons.save_rounded),
              label: Text(
                practicalMarksLoading
                    ? "Loading / Saving..."
                    : "Save Practical Marks",
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.deepPurple,
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 50),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),

          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: Colors.amber.shade50,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: Colors.amber.shade200),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  color: Colors.amber.shade800,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    hasAttendance
                        ? "Attendance is automatic and is not manually editable. "
                            "It will be taken from the existing attendance system."
                        : "Enter Performance, Report and Viva only. "
                            "The Total is calculated automatically.",
                    style: TextStyle(
                      color: Colors.amber.shade900,
                      fontSize: 11.5,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactPracticalHeader(String title, double maxMarks) {
    return SizedBox(
      width: 56,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(
            "/${maxMarks.toStringAsFixed(maxMarks % 1 == 0 ? 0 : 1)}",
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPracticalMarkField({
    required TextEditingController controller,
    required double maxMarks,
  }) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final hasValue = value.text.trim().isNotEmpty;

        return SizedBox(
          width: 56,
          child: Container(
            decoration: BoxDecoration(
              color: hasValue ? Colors.green.shade100 : Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: hasValue ? Colors.green.shade500 : Colors.grey.shade400,
                width: hasValue ? 1.2 : 1,
              ),
            ),
            child: TextField(
              controller: controller,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              textAlign: TextAlign.center,
              decoration: const InputDecoration(
                hintText: "0",
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 2, vertical: 10),
                isDense: true,
                border: InputBorder.none,
              ),
              onChanged: (text) {
                final parsed = double.tryParse(text.trim());
                if (parsed != null && parsed > maxMarks) {
                  showMsg("Maximum allowed is $maxMarks");
                }
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildAttendanceModule({
    required bool isTheory,
    required bool isPractical,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildHomeLink("Take Attendance"),

        const SizedBox(height: 8),

        Container(
          key: _attendanceSectionKey,
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: Colors.deepPurple.shade100,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.06),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: Colors.deepPurple.shade50,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.fact_check_rounded,
                  color: Colors.deepPurple,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  "Take Attendance",
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // ==================================================
        // EXISTING ATTENDANCE UI — PRESERVED
        // ==================================================

        buildDropdown(
          label: "Department",
          value: selectedDepartment,
          items: departments,
          onChanged: (val) {
            _lockCheckVersion++;
            setState(() {
              selectedDepartment = val;
              selectedSemester = null;
              semesters.clear();
              subjects.clear();
              students.clear();
              selectedSubject = null;
              selectedSection = null;
              attendance.clear();
              attendanceLocked = false;
            });
            loadSemesters();
          },
        ),

        buildDropdown(
          label: "Semester",
          value: selectedSemester,
          items: semesters,
          onChanged: (val) {
            _lockCheckVersion++;
            setState(() {
              selectedSemester = val;
              subjects.clear();
              students.clear();
              selectedSubject = null;
              selectedSection = null;
              attendance.clear();
              attendanceLocked = false;
            });
          },
        ),

        buildDatePicker(),

        const SizedBox(height: 8),

        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: loadSubjectsByDate,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text("Load Subjects"),
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 13),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(11),
              ),
            ),
          ),
        ),

        const SizedBox(height: 12),

        buildSubjectDropdown(),

        const SizedBox(height: 10),

        if (selectedSubject != null && selectedSection == null && isPractical)
          buildSectionDropdown(),

        const SizedBox(height: 15),

        if (attendanceLocked)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: Colors.green.shade50,
              border: Border.all(color: Colors.green.shade300),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.lock_rounded,
                  color: Colors.green.shade700,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    "Attendance Already Marked — Locked",
                    style: TextStyle(
                      color: Colors.green.shade700,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),

        if (students.isNotEmpty) buildAbsentSummary(),

        const SizedBox(height: 10),

        if (selectedSubject != null &&
            !isSaving &&
            students.isEmpty &&
            (isTheory || (isPractical && selectedSection != null)))
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(
              child: Text(
                "No students found",
                style: TextStyle(color: Colors.grey),
              ),
            ),
          ),

        if (students.isNotEmpty &&
            selectedSubject != null &&
            (isTheory || (isPractical && selectedSection != null)))
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed:
                  (isSaving || attendanceLocked) ? null : submitAttendance,
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(11),
                ),
              ),
              child: isSaving
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : Text(
                      attendanceLocked
                          ? "Attendance Locked"
                          : "Save Attendance",
                    ),
            ),
          ),

        const SizedBox(height: 15),

        ...students.asMap().entries.map(
              (entry) => buildStudentCard(
                entry.value,
                entry.key + 1,
              ),
            ),

        const SizedBox(height: 20),
      ],
    );
  }

  Widget _buildHomeLink(String currentPage) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: 5,
        vertical: 5,
      ),
      child: Row(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: _goHome,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 6,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.home_rounded,
                    color: Colors.deepPurple.shade700,
                    size: 19,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    "Home",
                    style: TextStyle(
                      color: Colors.deepPurple.shade700,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 4),
          Icon(
            Icons.chevron_right_rounded,
            color: Colors.grey.shade500,
            size: 18,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              currentPage,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.grey.shade700,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildComingSoonModulePage(String module) {
    final moduleInfo = _moduleInfo(module);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildHomeLink(module),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(22, 28, 22, 30),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Colors.deepPurple.shade800,
                Colors.deepPurple.shade500,
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                color: Colors.deepPurple.withValues(alpha: 0.18),
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            children: [
              Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  moduleInfo["icon"] as IconData,
                  color: Colors.white,
                  size: 40,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                module,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 23,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 7),
              Text(
                moduleInfo["subtitle"] as String,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: Colors.deepPurple.shade100,
            ),
          ),
          child: Column(
            children: [
              Icon(
                Icons.construction_rounded,
                color: Colors.deepPurple.shade400,
                size: 40,
              ),
              const SizedBox(height: 12),
              const Text(
                "Module Ready",
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 7),
              Text(
                "This module has its own page. "
                "Its full functionality will be added in the next "
                "step without changing your existing attendance system.",
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.grey.shade600,
                  height: 1.45,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _goHome,
                  icon: const Icon(Icons.home_rounded),
                  label: const Text("Back to Home"),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.deepPurple,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Map<String, dynamic> _moduleInfo(String module) {
    switch (module) {
      case "Practical Marks":
        return {
          "icon": Icons.science_rounded,
          "subtitle": "Enter and manage practical marks",
        };
      case "Class Tests":
        return {
          "icon": Icons.assignment_rounded,
          "subtitle": "Enter and manage class test marks",
        };
      case "House Test":
        return {
          "icon": Icons.bar_chart_rounded,
          "subtitle": "Enter and manage house test marks",
        };
      case "View Students":
        return {
          "icon": Icons.groups_rounded,
          "subtitle": "View students assigned to you",
        };
      case "Change Password":
        return {
          "icon": Icons.lock_rounded,
          "subtitle": "Keep your faculty account secure",
        };
      case "Personal Timetable":
        return {
          "icon": Icons.calendar_month_rounded,
          "subtitle": "View your personal teaching timetable",
        };
      case "Subject-wise Student List":
        return {
          "icon": Icons.groups_rounded,
          "subtitle": "View students subject by subject",
        };
      case "Attendance Reports":
        return {
          "icon": Icons.assessment_rounded,
          "subtitle": "View daily and subject-wise attendance",
        };
      case "Marks Reports & Export":
        return {
          "icon": Icons.picture_as_pdf_rounded,
          "subtitle": "View and export marks reports",
        };
      case "Notifications":
        return {
          "icon": Icons.notifications_active_rounded,
          "subtitle": "View reminders and timetable changes",
        };
      case "Profile Update":
        return {
          "icon": Icons.person_rounded,
          "subtitle": "Update your faculty profile",
        };
      case "Dark Mode":
        return {
          "icon": Icons.dark_mode_rounded,
          "subtitle": "Use a dark interface",
        };
      case "Desktop / Cloud Sync":
        return {
          "icon": Icons.cloud_sync_rounded,
          "subtitle": "Keep your data synchronized",
        };
      default:
        return {
          "icon": Icons.apps_rounded,
          "subtitle": "Faculty Portal module",
        };
    }
  }

  void _goHome() {
    if (!mounted) return;

    _lockCheckVersion++;

    setState(() {
      _selectedModule = null;
      _showAttendanceSection = false;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;

      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOutCubic,
      );
    });
  }

  //////////////////////////////////////////////////////
  /// DASHBOARD MENU
  //////////////////////////////////////////////////////

  Future<void> _openAttendanceModule() async {
    if (!mounted) return;

    setState(() {
      _selectedModule = "Take Attendance";
      _showAttendanceSection = true;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;

      _scrollController.jumpTo(0);
    });
  }

  void _openModule(String moduleName) {
    if (!mounted) return;

    setState(() {
      _selectedModule = moduleName;
      _showAttendanceSection = false;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      _scrollController.jumpTo(0);
    });
  }

  void _showModuleComingSoon(String moduleName) {
    showMsg(
      "$moduleName will be enabled in the next upgrade step",
      success: true,
    );
  }

  Widget _buildQuickActionCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Card(
      elevation: 2,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 14,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: Colors.deepPurple.shade50,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(
                  icon,
                  color: Colors.deepPurple,
                  size: 26,
                ),
              ),
              const SizedBox(height: 9),
              Text(
                title,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.grey.shade600,
                  fontSize: 10.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDashboardMenu() {
    // ==================================================
    // FACULTY PROFILE
    // ==================================================

    final facultyName = (ApiService.currentFacultyName ?? "").trim().isNotEmpty
        ? ApiService.currentFacultyName!.trim()
        : (ApiService.currentUser ?? "").trim();

    final facultyDesignation =
        (ApiService.currentFacultyDesignation ?? "").trim().isNotEmpty
            ? ApiService.currentFacultyDesignation!.trim()
            : "Academic Faculty";

    final departmentCount = departments.length;

    final semesterCount = facultyWorkload
        .map(
          (item) => item["semester"]?.toString().trim() ?? "",
        )
        .where((e) => e.isNotEmpty)
        .toSet()
        .length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ==================================================
        // FACULTY HERO
        // ==================================================
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          margin: const EdgeInsets.only(bottom: 18),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Colors.deepPurple.shade800,
                Colors.deepPurple.shade500,
                const Color(0xFF6F4BCB),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                color: Colors.deepPurple.withValues(alpha: 0.24),
                blurRadius: 16,
                offset: const Offset(0, 7),
              ),
            ],
          ),
          child: Stack(
            children: [
              Positioned(
                right: -18,
                top: -22,
                child: Container(
                  width: 110,
                  height: 110,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              Positioned(
                right: 18,
                bottom: -35,
                child: Container(
                  width: 90,
                  height: 90,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              Row(
                children: [
                  Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.24),
                      ),
                    ),
                    child: const Icon(
                      Icons.school_rounded,
                      color: Colors.white,
                      size: 36,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          "Faculty Portal",
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          facultyName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          facultyDesignation,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const Padding(
                padding: EdgeInsets.only(top: 88),
                child: Text(
                  "Educate  •  Inspire  •  Empower",
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 12.5,
                    fontStyle: FontStyle.italic,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),

        Row(
          children: [
            const Expanded(
              child: Text(
                "Academic Modules",
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Text(
              "Teaching Tools",
              style: TextStyle(
                color: Colors.deepPurple.shade400,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),

        const SizedBox(height: 10),

        GridView.count(
          crossAxisCount: 2,
          crossAxisSpacing: 11,
          mainAxisSpacing: 11,
          childAspectRatio: 1.28,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            _buildModernModuleCard(
              icon: Icons.fact_check_rounded,
              title: "Take Attendance",
              subtitle: "Mark today's attendance",
              onTap: _openAttendanceModule,
            ),
            _buildModernModuleCard(
              icon: Icons.science_rounded,
              title: "Practical Marks",
              subtitle: "Enter practical marks",
              onTap: () => _openModule("Practical Marks"),
            ),
            _buildModernModuleCard(
              icon: Icons.assignment_rounded,
              title: "Class Tests",
              subtitle: "Enter class test marks",
              onTap: () => _openModule("Class Tests"),
            ),
            _buildModernModuleCard(
              icon: Icons.bar_chart_rounded,
              title: "House Test",
              subtitle: "Enter house test marks",
              onTap: () => _openModule("House Test"),
            ),
            _buildModernModuleCard(
              icon: Icons.groups_rounded,
              title: "View Students",
              subtitle: "View assigned students",
              onTap: () => _openModule("View Students"),
            ),
            _buildModernModuleCard(
              icon: Icons.lock_rounded,
              title: "Change Password",
              subtitle: "Keep your account secure",
              onTap: () => _openModule("Change Password"),
            ),
          ],
        ),

        const SizedBox(height: 20),

        Row(
          children: [
            const Expanded(
              child: Text(
                "More Features",
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Text(
              "Everything You Need",
              style: TextStyle(
                color: Colors.deepPurple.shade400,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),

        const SizedBox(height: 10),

        GridView.count(
          crossAxisCount: 2,
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          childAspectRatio: 2.15,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            _buildFeatureCard(
              icon: Icons.calendar_month_rounded,
              title: "Personal Timetable",
              subtitle: "View your class schedule",
              onTap: () => _openModule("Personal Timetable"),
            ),
            _buildFeatureCard(
              icon: Icons.groups_rounded,
              title: "Subject-wise Students",
              subtitle: "View students by subject",
              onTap: () => _openModule("Subject-wise Student List"),
            ),
            _buildFeatureCard(
              icon: Icons.assessment_rounded,
              title: "Attendance Reports",
              subtitle: "Daily & subject-wise reports",
              onTap: () => _openModule("Attendance Reports"),
            ),
            _buildFeatureCard(
              icon: Icons.picture_as_pdf_rounded,
              title: "Marks Reports & Export",
              subtitle: "PDF / Excel reports",
              onTap: () => _openModule("Marks Reports & Export"),
            ),
            _buildFeatureCard(
              icon: Icons.notifications_active_rounded,
              title: "Notifications",
              subtitle: "Reminders & timetable changes",
              onTap: () => _openModule("Notifications"),
            ),
            _buildFeatureCard(
              icon: Icons.person_rounded,
              title: "Profile Update",
              subtitle: "Update name, email & phone",
              onTap: () => _openModule("Profile Update"),
            ),
            _buildFeatureCard(
              icon: Icons.dark_mode_rounded,
              title: "Dark Mode",
              subtitle: "Use a dark interface",
              onTap: () => _openModule("Dark Mode"),
            ),
            _buildFeatureCard(
              icon: Icons.cloud_sync_rounded,
              title: "Desktop / Cloud Sync",
              subtitle: "Keep data synchronized",
              onTap: () => _openModule("Desktop / Cloud Sync"),
            ),
          ],
        ),

        const SizedBox(height: 18),

        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Colors.deepPurple.shade50,
                Colors.white,
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: Colors.deepPurple.shade100,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: Colors.deepPurple.shade100,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: const Icon(
                      Icons.insights_rounded,
                      color: Colors.deepPurple,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      "Today at a glance",
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    "Stay Updated",
                    style: TextStyle(
                      color: Colors.deepPurple.shade400,
                      fontSize: 11.5,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _buildGlanceItem(
                      icon: Icons.account_balance_rounded,
                      value: departmentCount.toString(),
                      label: "Departments",
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildGlanceItem(
                      icon: Icons.school_rounded,
                      value: semesterCount.toString(),
                      label: "Semesters",
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildGlanceItem(
                      icon: Icons.menu_book_rounded,
                      value: subjects.length.toString(),
                      label: "Subjects Loaded",
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 13),
              Center(
                child: Text(
                  "Teaching is not a profession, it's a lifelong impact.",
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.deepPurple.shade400,
                    fontSize: 11.5,
                    fontStyle: FontStyle.italic,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: logout,
            icon: const Icon(Icons.logout_rounded),
            label: const Text("Logout from Faculty Portal"),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.deepPurple,
              side: BorderSide(
                color: Colors.deepPurple.shade200,
              ),
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildModernModuleCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Card(
      elevation: 2,
      shadowColor: Colors.black.withValues(alpha: 0.08),
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(17),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(17),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 13, 10, 11),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 49,
                height: 49,
                decoration: BoxDecoration(
                  color: Colors.deepPurple.shade50,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  icon,
                  color: Colors.deepPurple.shade700,
                  size: 27,
                ),
              ),
              const SizedBox(height: 9),
              Text(
                title,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.grey.shade600,
                  fontSize: 10.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFeatureCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Card(
      elevation: 1.5,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(15),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(15),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 8,
          ),
          child: Row(
            children: [
              Container(
                width: 39,
                height: 39,
                decoration: BoxDecoration(
                  color: Colors.deepPurple.shade50,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  icon,
                  color: Colors.deepPurple.shade700,
                  size: 21,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 11.8,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.grey.shade600,
                        fontSize: 9.5,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: Colors.grey.shade400,
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGlanceItem({
    required IconData icon,
    required String value,
    required String label,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 8,
        vertical: 11,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: Colors.grey.shade100,
        ),
      ),
      child: Column(
        children: [
          Icon(
            icon,
            color: Colors.deepPurple,
            size: 22,
          ),
          const SizedBox(height: 5),
          Text(
            value,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.grey.shade600,
              fontSize: 9.5,
            ),
          ),
        ],
      ),
    );
  }

  //////////////////////////////////////////////////////
  /// UI HELPERS
  //////////////////////////////////////////////////////

  Widget buildDropdown({
    required String label,
    required String? value,
    required List<String> items,
    required Function(String?) onChanged,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<String>(
        initialValue: value, // ✅ FIXED (not initialValue)
        decoration: InputDecoration(
          labelText: label,
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
        items: items
            .map((e) => DropdownMenuItem(value: e, child: Text(e)))
            .toList(),
        onChanged: onChanged,
      ),
    );
  }

  Widget buildSubjectDropdown() {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<Map<String, dynamic>>(
        value: selectedSubject, // ✅ FIXED (not initialValue)
        decoration: InputDecoration(
          labelText: "Subject",
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        items: subjects
            .map((e) => DropdownMenuItem<Map<String, dynamic>>(
                  value: e,
                  child: Text(
                    "${e["is_substitute"] == true ? "*" : ""}"
                    "${e["subject_name"]} (${e["subject_id"]})",
                    overflow: TextOverflow.ellipsis,
                  ),
                ))
            .toList(),

        // =====================================================
        // 🔥 FINAL SMART HANDLER (NO BUGS)
        // =====================================================
        onChanged: (val) async {
          if (val == null) return;

          _lockCheckVersion++;
          setState(() {
            selectedSubject = val;
            selectedSection = null;
            students.clear();
            attendance.clear();
            attendanceLocked = false;
          });

          // 🔥 SAFE TYPE DETECTION
          final type = (val["type"] ?? "").toString().toLowerCase().trim();

          // =====================================================
          // ✅ THEORY → AUTO LOAD (ALL)
          // =====================================================
          if (type == "th" || type == "theory") {
            setState(() {
              selectedSection = "all";
            });

            await loadStudents();
            return;
          }

          // =====================================================
          // ✅ PRACTICAL / LAB → SECTION LOGIC
          // =====================================================
          final sections = (val["sections"] as List?) ?? [];

          // 🔥 Normalize (extra safety)
          final cleanSections = sections
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toSet()
              .toList();

          // ❌ No section found
          if (cleanSections.isEmpty) {
            showMsg("No section found in timetable");
            return;
          }

          // ✅ ONLY ONE SECTION → AUTO SELECT + LOAD
          if (cleanSections.length == 1) {
            setState(() {
              selectedSection = cleanSections.first;
            });

            await loadStudents();
            return;
          }

          // 🔥 MULTIPLE SECTIONS → WAIT FOR USER
          setState(() {
            selectedSection = null;
          });

          showMsg("Please select section");
        },
      ),
    );
  }

  Widget buildSectionDropdown() {
    final sections = (selectedSubject?["sections"] as List?) ?? [];

    if (sections.isEmpty) {
      return const SizedBox(); // 🔥 prevent crash
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<String>(
        value: selectedSection,
        decoration: InputDecoration(
          labelText: "Select Section",
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        items: sections
            .map((e) => DropdownMenuItem(
                  value: e.toString(),
                  child: Text("Section ${e.toString()}"),
                ))
            .toList(),
        onChanged: (val) {
          _lockCheckVersion++;
          setState(() {
            selectedSection = val;
            attendanceLocked = false;
            students.clear();
            attendance.clear();
          });
          if (val != null) loadStudents();
        },
      ),
    );
  }

  Widget buildDatePicker() {
    return InkWell(
      onTap: () async {
        DateTime? picked = await showDatePicker(
          context: context,
          initialDate: selectedDate,
          firstDate: DateTime(2020),
          lastDate: DateTime.now(),
        );
        if (picked != null) {
          _lockCheckVersion++;
          setState(() {
            selectedDate = picked;
            subjects.clear();
            selectedSubject = null;
            selectedSection = null;
            students.clear();
            attendance.clear();
            attendanceLocked = false;
          });
        }
      },
      child: InputDecorator(
        decoration: const InputDecoration(labelText: "Select Date"),
        child: Text(DateFormat('dd MMM yyyy').format(selectedDate)),
      ),
    );
  }

  Widget buildStudentCard(
    Map<String, dynamic> student,
    int index,
  ) {
    final sbrn = student["sbrn"].toString();

    final isPresent = attendance[sbrn] ?? true;

    // ==================================================
    // 🔒 LOCKED MODE
    //
    // Present:
    //   green background + green text + check icon
    //
    // Absent:
    //   normal white card + normal dark text
    //   + grey cancel icon
    //
    // No checkbox is displayed.
    // ==================================================
    if (attendanceLocked) {
      return Card(
        color: isPresent ? Colors.green.shade50 : Colors.white,
        child: ListTile(
          leading: Text(
            index.toString(),
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: isPresent ? Colors.green.shade700 : Colors.black87,
            ),
          ),
          title: Text(
            student["name"].toString(),
            style: TextStyle(
              color: isPresent ? Colors.green.shade700 : Colors.black87,
              fontWeight: isPresent ? FontWeight.bold : FontWeight.normal,
            ),
          ),
          subtitle: Text(
            student["sbrn"].toString(),
          ),
          trailing: Icon(
            isPresent ? Icons.check_circle : Icons.cancel,
            color: isPresent ? Colors.green : Colors.grey,
          ),
        ),
      );
    }

    // ==================================================
    // ✏️ EDITABLE MODE
    // ==================================================
    return Card(
      color: isPresent ? Colors.white : Colors.red.shade100,
      child: ListTile(
        leading: Text(
          index.toString(),
        ),
        title: Text(
          student["name"].toString(),
          style: TextStyle(
            color: isPresent ? Colors.black : Colors.red,
            fontWeight: isPresent ? FontWeight.normal : FontWeight.bold,
          ),
        ),
        subtitle: Text(
          student["sbrn"].toString(),
        ),
        trailing: Checkbox(
          value: isPresent,
          onChanged: (attendanceLocked || isSaving)
              ? null
              : (value) {
                  setState(() {
                    attendance[sbrn] = value ?? true;
                  });
                },
        ),
      ),
    );
  }

  Widget buildAbsentSummary() {
    final absent = attendance.values.where((e) => e == false).length;

    return Container(
      padding: const EdgeInsets.all(10),
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.orange.shade100,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        "Absent Students: $absent",
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
    );
  }
}
