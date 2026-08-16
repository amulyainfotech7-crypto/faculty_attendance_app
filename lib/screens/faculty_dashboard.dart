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
  List<Map<String, dynamic>> subjects = [];
  List<Map<String, dynamic>> students = [];

  String? selectedDepartment;
  String? selectedSemester;
  Map<String, dynamic>? selectedSubject;
  String? selectedSection;

  Map<String, bool> attendance = {};
  DateTime selectedDate = DateTime.now();

  bool isSaving = false;
  bool attendanceLocked = false;

  // 🔥 ADD THIS
  final ScrollController _scrollController = ScrollController();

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
      final data = await ApiService.getDepartments();

      if (!mounted) return;

      setState(() {
        departments = data;
      });
    } catch (e) {
      print("loadDepartments error: $e");
    }
  }

//////////////////////////////////////////////////////
  /// LOAD SEMESTERS
//////////////////////////////////////////////////////

  Future<void> loadSemesters() async {
    final dept = selectedDepartment;
    if (dept == null || dept.isEmpty) return;

    try {
      final data = await ApiService.getSemesters(dept);

      if (!mounted) return;

      setState(() {
        semesters = data;
        selectedSemester = null;
        subjects.clear();
        students.clear();
      });
    } catch (e) {
      print("loadSemesters error: $e");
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
    final dept = selectedDepartment;
    final sem = selectedSemester;
    final sec = selectedSection;

    if (dept == null || sem == null || sec == null) return;

    try {
      final data = await ApiService.getStudents(
        department: dept,
        semester: sem,
        section: sec,
      );

      if (!mounted) return;

      setState(() {
        students = data;
        attendance = {for (var s in students) s["sbrn"].toString(): true};
      });

      // 🔥 Do NOT block UI
      checkAttendanceLock();
    } catch (e) {
      print("loadStudents error: $e");
      showMsg("Failed to load students");
    }
  }

  //////////////////////////////////////////////////////
  /// CHECK LOCK
  //////////////////////////////////////////////////////

  Future<void> checkAttendanceLock() async {
    final sem = selectedSemester;
    final sec = selectedSection;
    final subj = selectedSubject;

    if (sem == null || sec == null || subj == null) return;

    final dateStr = DateFormat('yyyy-MM-dd').format(selectedDate);

    try {
      final exists = await ApiService.isAttendanceMarked(
        semester: sem,
        section: sec,
        subject: subj["subject_id"].toString(),
        date: dateStr,
      );

      if (!mounted) return;

      setState(() => attendanceLocked = exists);

      if (exists) {
        showMsg("Attendance already marked");
      }
    } catch (e) {
      print("checkAttendanceLock error: $e");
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
    // 🔒 already locked
    if (attendanceLocked) {
      showMsg("Attendance already marked");
      return;
    }

    // ❗ basic validation
    if (selectedSubject == null || selectedSection == null) {
      showMsg("Please select subject and section");
      return;
    }

    // ❗ no students loaded
    if (students.isEmpty) {
      showMsg("No students found for this class");
      return;
    }

    // 🔥 CONFIRM BEFORE SUBMIT
    final confirm = await confirmSubmit();
    if (!confirm) return;

    setState(() => isSaving = true);

    try {
      final dateStr = DateFormat('yyyy-MM-dd').format(selectedDate);

      final attendanceList = attendance.entries
          .map((e) => {
                "sbrn": e.key,
                "present": e.value,
              })
          .toList();

      final response = await ApiService.markAttendance(
        department: selectedDepartment!,
        semester: selectedSemester!,
        section: selectedSection!,
        subject: selectedSubject!["subject_id"].toString(),
        date: dateStr,
        attendanceList: attendanceList,
      );

      if (!mounted) return;

      setState(() => isSaving = false);

      final status = (response["status"] ?? "").toString();

      // ✅ SUCCESS
      if (status == "saved") {
        setState(() => attendanceLocked = true);
        showMsg("Attendance saved successfully", success: true);
        return;
      }

      // 🔒 ALREADY MARKED
      if (status == "already_marked") {
        setState(() => attendanceLocked = true);
        showMsg("Attendance already marked");
        return;
      }

      // 📅 NO PERIOD TODAY
      if (status == "no_period") {
        showMsg("No period today");
        return;
      }

      // ❌ FALLBACK
      showMsg(response["message"] ?? "Failed to save attendance");
    } catch (e) {
      setState(() => isSaving = false);
      showMsg("Error: $e");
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

    return Scaffold(
      appBar: AppBar(
        title: const Text("Faculty Dashboard"),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: logout,
          ),
        ],
      ),
      body: SingleChildScrollView(
        controller: _scrollController,
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            // Department Dropdown
            buildDropdown(
              label: "Department",
              value: selectedDepartment,
              items: departments,
              onChanged: (val) {
                setState(() {
                  selectedDepartment = val;
                  selectedSemester = null;
                  subjects.clear();
                  students.clear();
                });
                loadSemesters();
              },
            ),

            // Semester Dropdown
            buildDropdown(
              label: "Semester",
              value: selectedSemester,
              items: semesters,
              onChanged: (val) {
                setState(() {
                  selectedSemester = val;
                  subjects.clear();
                  students.clear();
                });
              },
            ),

            // Date Picker
            buildDatePicker(),

            const SizedBox(height: 8),

            // Load Subjects Button
            ElevatedButton(
              onPressed: loadSubjectsByDate,
              child: const Text("Load Subjects"),
            ),

            const SizedBox(height: 12),

            // Subject Dropdown
            buildSubjectDropdown(),

            const SizedBox(height: 10),

            // ✅ SHOW SECTION ONLY ONCE (FIXED)
            if (selectedSubject != null &&
                selectedSection == null && // 🔥 important improvement
                isPractical)
              buildSectionDropdown(),

            const SizedBox(height: 15),

            // Absent summary
            if (students.isNotEmpty) buildAbsentSummary(),

            const SizedBox(height: 10),

            // Smart empty message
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

            // Save Button
            if (students.isNotEmpty &&
                selectedSubject != null &&
                (isTheory || (isPractical && selectedSection != null)))
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed:
                      (isSaving || attendanceLocked) ? null : submitAttendance,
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

            const SizedBox(height: 10),

            const SizedBox(height: 15),

            // Student list
            ...students
                .asMap()
                .entries
                .map((entry) => buildStudentCard(entry.value, entry.key + 1)),

            const SizedBox(height: 20),
          ],
        ),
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
                    "${e["subject_name"]} (${e["type"]})",
                    overflow: TextOverflow.ellipsis,
                  ),
                ))
            .toList(),

        // =====================================================
        // 🔥 FINAL SMART HANDLER (NO BUGS)
        // =====================================================
        onChanged: (val) async {
          if (val == null) return;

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
          setState(() => selectedSection = val);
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
          setState(() => selectedDate = picked);
        }
      },
      child: InputDecorator(
        decoration: const InputDecoration(labelText: "Select Date"),
        child: Text(DateFormat('dd MMM yyyy').format(selectedDate)),
      ),
    );
  }

  Widget buildStudentCard(Map<String, dynamic> student, int index) {
    final sbrn = student["sbrn"].toString();
    final isPresent = attendance[sbrn] ?? true;

    return Card(
      color: isPresent ? Colors.white : Colors.red.shade100, // 🔥 highlight
      child: ListTile(
        leading: Text(index.toString()),
        title: Text(
          student["name"].toString(),
          style: TextStyle(
            color: isPresent ? Colors.black : Colors.red, // 🔥 text color
            fontWeight: isPresent ? FontWeight.normal : FontWeight.bold,
          ),
        ),
        subtitle: Text(student["sbrn"].toString()),
        trailing: Checkbox(
          value: isPresent,
          onChanged: attendanceLocked
              ? null
              : (val) {
                  setState(() {
                    attendance[sbrn] = val ?? true;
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
