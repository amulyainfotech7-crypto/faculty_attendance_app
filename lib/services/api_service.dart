import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class ApiService {
  //////////////////////////////////////////////////////
  /// CONFIGURATION
  //////////////////////////////////////////////////////

  static const bool allowLocalFallback = false;
  static const bool isCloudMode = true;

  static const String cloudUrl = "https://attendance-api-67cs.onrender.com";

  static const String localWindowsUrl = "http://127.0.0.1:8000";

  static const String localAndroidUrl = "http://10.0.2.2:8000";

  static const Duration requestTimeout = Duration(seconds: 15);

  //////////////////////////////////////////////////////
  /// HEALTH CHECK (WAKE RENDER)
  //////////////////////////////////////////////////////

  static Future<void> pingHealth() async {
    try {
      final url = Uri.parse("$cloudUrl/health");

      await http.get(url).timeout(const Duration(seconds: 8));
    } catch (_) {}
  }

  //////////////////////////////////////////////////////
  /// URL RESOLVER
  //////////////////////////////////////////////////////

  static String get localBaseUrl {
    if (Platform.isAndroid) {
      return localAndroidUrl;
    }

    if (Platform.isIOS) {
      return "http://127.0.0.1:8000";
    }

    return localWindowsUrl;
  }

  //////////////////////////////////////////////////////
  /// SESSION DATA
  //////////////////////////////////////////////////////

  // Login username.
  // Example: cse08
  static String? currentUser;

  // Login/account role.
  // Example: Admin / Faculty
  static String? currentRole;

  // Authentication token.
  static String? token;

  // Faculty ID of the currently logged-in faculty.
  // Example: CSE08
  static String? currentFacultyId;

  // Actual faculty display name.
  // Example: Sh. Sushil Kumar Rana
  static String? currentFacultyName;

  // Faculty designation.
  // Example: Computer Assistant
  static String? currentFacultyDesignation;

  // Faculty department.
  // Example: CSE
  static String? currentFacultyDepartment;

  static Map<String, String> get headers {
    return {
      "Content-Type": "application/json",
      if (token != null && token!.isNotEmpty) "Authorization": "Bearer $token",
    };
  }

  //////////////////////////////////////////////////////
  /// LOAD SESSION
  //////////////////////////////////////////////////////

  static Future<void> loadSession() async {
    final prefs = await SharedPreferences.getInstance();

    currentUser = prefs.getString("user");
    currentRole = prefs.getString("role");
    token = prefs.getString("token");

    currentFacultyId = prefs.getString("faculty_id");

    currentFacultyName = prefs.getString("faculty_name");

    currentFacultyDesignation = prefs.getString("faculty_designation");

    currentFacultyDepartment = prefs.getString("faculty_department");

    if (currentUser?.trim().isEmpty ?? true) {
      currentUser = null;
    }

    if (currentRole?.trim().isEmpty ?? true) {
      currentRole = null;
    }

    if (token?.trim().isEmpty ?? true) {
      token = null;
    }

    if (currentFacultyId?.trim().isEmpty ?? true) {
      currentFacultyId = null;
    }

    if (currentFacultyName?.trim().isEmpty ?? true) {
      currentFacultyName = null;
    }

    if (currentFacultyDesignation?.trim().isEmpty ?? true) {
      currentFacultyDesignation = null;
    }

    if (currentFacultyDepartment?.trim().isEmpty ?? true) {
      currentFacultyDepartment = null;
    }
  }

  //////////////////////////////////////////////////////
  /// SAVE SESSION
  //////////////////////////////////////////////////////

  static Future<void> _saveSession() async {
    final prefs = await SharedPreferences.getInstance();

    await prefs.setString(
      "user",
      currentUser ?? "",
    );

    await prefs.setString(
      "role",
      currentRole ?? "",
    );

    await prefs.setString(
      "token",
      token ?? "",
    );

    await prefs.setString(
      "faculty_id",
      currentFacultyId ?? "",
    );

    await prefs.setString(
      "faculty_name",
      currentFacultyName ?? "",
    );

    await prefs.setString(
      "faculty_designation",
      currentFacultyDesignation ?? "",
    );

    await prefs.setString(
      "faculty_department",
      currentFacultyDepartment ?? "",
    );
  }

  //////////////////////////////////////////////////////
  /// SAFE GET (Cloud First, No Permanent Switch)
  //////////////////////////////////////////////////////

  static Future<dynamic> _safeGet(String endpoint) async {
    // 1️⃣ Try Cloud
    try {
      final url = Uri.parse("$cloudUrl$endpoint");

      final res = await http
          .get(
            url,
            headers: headers,
          )
          .timeout(requestTimeout);

      if (res.statusCode == 200 && res.body.isNotEmpty) {
        return jsonDecode(res.body);
      }
    } catch (e) {
      print("Cloud GET failed: $e");
    }

    // 2️⃣ Optional Local fallback (DEV ONLY)
    if (allowLocalFallback) {
      try {
        final url = Uri.parse("$localBaseUrl$endpoint");

        final res = await http
            .get(
              url,
              headers: headers,
            )
            .timeout(requestTimeout);

        if (res.statusCode == 200 && res.body.isNotEmpty) {
          return jsonDecode(res.body);
        }
      } catch (e) {
        print("Local GET failed: $e");
      }
    }

    return null;
  }

  //////////////////////////////////////////////////////
  /// SAFE POST
  //////////////////////////////////////////////////////

  static Future<Map<String, dynamic>> _safePost(
      String endpoint, dynamic body) async {
    // 1️⃣ Try Cloud
    try {
      final url = Uri.parse("$cloudUrl$endpoint");

      final res = await http
          .post(
            url,
            headers: headers,
            body: jsonEncode(body),
          )
          .timeout(requestTimeout);

      final data = res.body.isNotEmpty ? jsonDecode(res.body) : {};

      return {
        "http_status": res.statusCode,
        "body": data,
      };
    } catch (e) {
      print("Cloud POST failed: $e");
    }

    // 2️⃣ Optional Local fallback
    if (allowLocalFallback) {
      try {
        final url = Uri.parse("$localBaseUrl$endpoint");

        final res = await http
            .post(
              url,
              headers: headers,
              body: jsonEncode(body),
            )
            .timeout(requestTimeout);

        final data = res.body.isNotEmpty ? jsonDecode(res.body) : {};

        return {
          "http_status": res.statusCode,
          "body": data,
        };
      } catch (e) {
        print("Local POST failed: $e");
      }
    }

    return {
      "http_status": 500,
      "body": {"detail": "Server unreachable"},
    };
  }

  //////////////////////////////////////////////////////
  /// LOGIN
  //////////////////////////////////////////////////////

  static Future<Map<String, dynamic>> login(
      String username, String password) async {
    final result = await _safePost(
      "/login",
      {
        "username": username,
        "password": password,
      },
    );

    if (result["http_status"] == 200) {
      final body = Map<String, dynamic>.from(
        result["body"] ?? {},
      );

      // ------------------------------------------------
      // Store authenticated session
      // ------------------------------------------------
      currentUser = body["username"]?.toString();

      currentRole = body["role"]?.toString();

      token = body["token"]?.toString();

      currentFacultyId = body["faculty_id"]?.toString();

      currentFacultyName = body["name"]?.toString();

      currentFacultyDesignation = body["designation"]?.toString();

      currentFacultyDepartment = body["department"]?.toString();

      // ------------------------------------------------
      // Safety cleanup
      // ------------------------------------------------
      if (currentUser?.trim().isEmpty ?? true) {
        currentUser = username.trim();
      }

      if (currentRole?.trim().isEmpty ?? true) {
        currentRole = null;
      }

      if (currentFacultyId?.trim().isEmpty ?? true) {
        currentFacultyId = null;
      }

      if (currentFacultyName?.trim().isEmpty ?? true) {
        currentFacultyName = null;
      }

      if (currentFacultyDesignation?.trim().isEmpty ?? true) {
        currentFacultyDesignation = null;
      }

      if (currentFacultyDepartment?.trim().isEmpty ?? true) {
        currentFacultyDepartment = null;
      }

      // ------------------------------------------------
      // Persist session
      // ------------------------------------------------
      await _saveSession();

      // ------------------------------------------------
      // Return complete login information to caller
      // ------------------------------------------------
      return {
        "success": true,
        "username": currentUser,
        "role": currentRole,
        "faculty_id": currentFacultyId,

        // Password is intentionally NEVER returned.
      };
    }

    return {
      "success": false,
      "message": result["body"]["detail"] ?? "Login failed",
    };
  }

  //////////////////////////////////////////////////////
  /// GET DEPARTMENTS
  //////////////////////////////////////////////////////

  static Future<List<String>> getDepartments() async {
    final data = await _safeGet("/departments");

    if (data == null) return [];

    return List<String>.from(data);
  }

  //////////////////////////////////////////////////////
  /// GET FACULTY WORKLOAD
  //////////////////////////////////////////////////////

  static Future<List<Map<String, dynamic>>> getFacultyWorkload() async {
    final facultyId = currentFacultyId;

    if (facultyId == null || facultyId.trim().isEmpty) {
      print("❌ Faculty ID is missing");
      return [];
    }

    final data = await _safeGet(
      "/faculty-workload?faculty_id="
      "${Uri.encodeComponent(facultyId)}",
    );

    if (data == null) return [];

    final workload = data["workload"];

    if (workload == null) return [];

    return List<Map<String, dynamic>>.from(workload);
  }

  //////////////////////////////////////////////////////
  /// GET SEMESTERS
  //////////////////////////////////////////////////////

  static Future<List<String>> getSemesters(String dept) async {
    final data = await _safeGet(
      "/semesters?department="
      "${Uri.encodeComponent(dept)}",
    );

    if (data == null) return [];

    return List<String>.from(data);
  }

  //////////////////////////////////////////////////////
  /// GET SUBJECTS BY DATE
  //////////////////////////////////////////////////////

  static Future<List<Map<String, dynamic>>> getSubjectsByDate({
    required String department,
    required String semester,
    required String date,
  }) async {
    final data = await _safeGet(
      "/subjects-by-date"
      "?department="
      "${Uri.encodeComponent(department)}"
      "&semester="
      "${Uri.encodeComponent(semester)}"
      "&date=$date"
      "&faculty_id="
      "${Uri.encodeComponent(currentFacultyId ?? '')}",
    );

    if (data == null) return [];

    return List<Map<String, dynamic>>.from(data);
  }

  //////////////////////////////////////////////////////
  /// GET PRACTICAL MARKS SUBJECTS
  ///
  /// Loads practical/lab subjects assigned to the
  /// currently logged-in faculty for the selected
  /// department and semester.
  ///
  /// This is intentionally separate from the attendance
  /// subject API. Attendance logic is not changed here.
  //////////////////////////////////////////////////////

  static Future<List<Map<String, dynamic>>> getPracticalSubjects({
    required String department,
    required String semester,
  }) async {
    final facultyId = (currentFacultyId ?? '').trim();

    if (facultyId.isEmpty) {
      print('❌ Practical subjects: Faculty ID is missing');
      return [];
    }

    if (department.trim().isEmpty || semester.trim().isEmpty) {
      print(
        '⚠️ Practical subjects skipped: '
        'department/semester is missing',
      );
      return [];
    }

    final data = await _safeGet(
      '/practical-subjects'
      '?faculty_id=${Uri.encodeComponent(facultyId)}'
      '&department=${Uri.encodeComponent(department.trim())}'
      '&semester=${Uri.encodeComponent(semester.trim())}',
    );

    if (data == null) {
      print('⚠️ Practical subjects: server returned no data');
      return [];
    }

    if (data is! Map) {
      print(
        '⚠️ Practical subjects: unexpected response '
        '${data.runtimeType}',
      );
      return [];
    }

    final subjects = data['subjects'];

    if (subjects is! List) {
      print('⚠️ Practical subjects: subjects list is missing');
      return [];
    }

    final result = <Map<String, dynamic>>[];

    for (final item in subjects) {
      if (item is Map) {
        result.add(Map<String, dynamic>.from(item));
      }
    }

    print(
      '📚 PRACTICAL SUBJECTS LOADED → '
      'Faculty=$facultyId | '
      'Department=${department.trim()} | '
      'Semester=${semester.trim()} | '
      'Subjects=${result.length}',
    );

    return result;
  }

  //////////////////////////////////////////////////////
  /// PRACTICAL NUMBERS
  ///
  /// Ambota supports Practical 1 through Practical 15.
  /// Numbered practical names must be preserved exactly
  /// because each practical is a separate marks entry.
  //////////////////////////////////////////////////////

  static List<String> getPracticalNumbers() {
    return List<String>.generate(
      15,
      (index) => 'Practical ${index + 1}',
    );
  }

  //////////////////////////////////////////////////////
  /// PRACTICAL SCHEME
  ///
  /// N-2026:
  ///   1st + 2nd Semester
  ///   Performance /30
  ///   Report /5
  ///   Viva /10
  ///   Attendance /5
  ///   Total /50
  ///
  /// N-2022:
  ///   3rd Semester onward
  ///   Performance /24
  ///   Report /8
  ///   Viva /8
  ///   Total /40
  ///
  /// This helper only describes the scheme for the UI.
  /// It does not alter attendance or marks storage.
  //////////////////////////////////////////////////////

  static Map<String, dynamic> getPracticalScheme(String semester) {
    final normalized = semester.trim().toLowerCase();

    final isN2026 = normalized == '1st semester' ||
        normalized == '2nd semester' ||
        normalized == '1st' ||
        normalized == '2nd';

    if (isN2026) {
      return {
        'scheme': 'N-2026',
        'performance_max': 30,
        'report_max': 5,
        'viva_max': 10,
        'attendance_max': 5,
        'total_max': 50,
        'has_attendance': true,
      };
    }

    return {
      'scheme': 'N-2022',
      'performance_max': 24,
      'report_max': 8,
      'viva_max': 8,
      'attendance_max': 0,
      'total_max': 40,
      'has_attendance': false,
    };
  }

  //////////////////////////////////////////////////////
  /// GET PRACTICAL MARKS
  ///
  /// Loads the saved practical component marks for the
  /// selected faculty + department + semester + subject
  /// + section + numbered practical.
  ///
  /// Attendance is returned by the backend as automatic
  /// marks for N-2026. It is never sent as an editable
  /// value from the app.
  //////////////////////////////////////////////////////

  static Future<Map<String, dynamic>?> getPracticalMarks({
    required String department,
    required String semester,
    required String subjectId,
    required String section,
    required String practicalNumber,
  }) async {
    final facultyId = (currentFacultyId ?? '').trim();

    if (facultyId.isEmpty) {
      print('❌ Practical marks load: Faculty ID is missing');
      return null;
    }

    if (department.trim().isEmpty ||
        semester.trim().isEmpty ||
        subjectId.trim().isEmpty ||
        section.trim().isEmpty ||
        practicalNumber.trim().isEmpty) {
      print(
        '⚠️ Practical marks load skipped: '
        'required selection is missing',
      );
      return null;
    }

    final data = await _safeGet(
      '/practical-marks'
      '?faculty_id=${Uri.encodeComponent(facultyId)}'
      '&department=${Uri.encodeComponent(department.trim())}'
      '&semester=${Uri.encodeComponent(semester.trim())}'
      '&subject_id=${Uri.encodeComponent(subjectId.trim())}'
      '&section=${Uri.encodeComponent(section.trim())}'
      '&practical_number=${Uri.encodeComponent(practicalNumber.trim())}',
    );

    if (data == null) {
      print('⚠️ Practical marks load: server returned no data');
      return null;
    }

    if (data is! Map) {
      print(
        '⚠️ Practical marks load: unexpected response '
        '${data.runtimeType}',
      );
      return null;
    }

    final result = Map<String, dynamic>.from(data);

    print(
      '📥 PRACTICAL MARKS LOADED → '
      'Faculty=$facultyId | '
      'Department=${department.trim()} | '
      'Semester=${semester.trim()} | '
      'Subject=$subjectId | '
      'Section=${section.trim()} | '
      'Practical=${practicalNumber.trim()} | '
      'Students=${result['students'] is List ? (result['students'] as List).length : 0}',
    );

    return result;
  }

  //////////////////////////////////////////////////////
  /// SAVE PRACTICAL MARKS
  ///
  /// Saves only editable practical components:
  ///   performance
  ///   report
  ///   viva
  ///
  /// The backend calculates/returns automatic attendance
  /// for N-2026. Attendance is deliberately excluded from
  /// this payload so the existing attendance logic remains
  /// the single source of truth.
  ///
  /// Each student map must contain:
  ///   sbrn
  ///   performance / report / viva (optional when blank)
  //////////////////////////////////////////////////////

  static Future<Map<String, dynamic>> savePracticalMarks({
    required String department,
    required String semester,
    required String subjectId,
    required String section,
    required String practicalNumber,
    required List<Map<String, dynamic>> students,
  }) async {
    final facultyId = (currentFacultyId ?? '').trim();

    if (facultyId.isEmpty) {
      return {
        'http_status': 0,
        'body': {
          'status': 'error',
          'message': 'Faculty ID is missing',
        },
      };
    }

    if (department.trim().isEmpty ||
        semester.trim().isEmpty ||
        subjectId.trim().isEmpty ||
        section.trim().isEmpty ||
        practicalNumber.trim().isEmpty) {
      return {
        'http_status': 0,
        'body': {
          'status': 'error',
          'message': 'Required practical selection is missing',
        },
      };
    }

    // --------------------------------------------------
    // Never send attendance as an editable field.
    // Null is preserved for blank fields so the backend can
    // clear a previously saved component.
    // --------------------------------------------------
    final sanitizedStudents = <Map<String, dynamic>>[];

    for (final item in students) {
      final row = <String, dynamic>{};

      final sbrn = (item['sbrn'] ?? '').toString().trim();
      if (sbrn.isEmpty) {
        continue;
      }

      row['sbrn'] = sbrn;

      for (final key in const [
        'performance',
        'report',
        'viva',
      ]) {
        if (!item.containsKey(key)) {
          continue;
        }

        // Keep null: it explicitly means clear this component.
        final value = item[key];
        if (value == null) {
          row[key] = null;
          continue;
        }

        if (value is String && value.trim().isEmpty) {
          row[key] = null;
          continue;
        }

        row[key] = value;
      }

      sanitizedStudents.add(row);
    }

    final result = await _safePost(
      '/practical-marks',
      {
        'faculty_id': facultyId,
        'department': department.trim(),
        'semester': semester.trim(),
        'subject_id': subjectId.trim(),
        'section': section.trim(),
        'practical_number': practicalNumber.trim(),
        'students': sanitizedStudents,
      },
    );

    print(
      '💾 PRACTICAL MARKS SAVE → '
      'Faculty=$facultyId | '
      'Department=${department.trim()} | '
      'Semester=${semester.trim()} | '
      'Subject=${subjectId.trim()} | '
      'Section=${section.trim()} | '
      'Practical=${practicalNumber.trim()} | '
      'Students=${sanitizedStudents.length} | '
      'HTTP=${result['http_status']}',
    );

    return result;
  }

  //////////////////////////////////////////////////////
  /// GET STUDENTS
  //////////////////////////////////////////////////////

  static Future<List<Map<String, dynamic>>> getStudents({
    required String department,
    required String semester,
    required String section,
  }) async {
    final data = await _safeGet(
      "/students"
      "?department="
      "${Uri.encodeComponent(department)}"
      "&semester="
      "${Uri.encodeComponent(semester)}"
      "&section="
      "${Uri.encodeComponent(section)}",
    );

    if (data == null) return [];

    return List<Map<String, dynamic>>.from(data);
  }

  //////////////////////////////////////////////////////
  /// MARK ATTENDANCE
  //////////////////////////////////////////////////////

  static Future<Map<String, dynamic>> markAttendance({
    required String department,
    required String semester,
    required String section,
    required String subject,
    required String date,
    required List<Map<String, dynamic>> attendanceList,
  }) async {
    final result = await _safePost(
      "/mark-attendance",
      {
        "department": department,
        "semester": semester,
        "section": section,
        "subject": subject,
        "date": date,
        "attendance": attendanceList,
      },
    );

    if (result["http_status"] == 200) {
      return Map<String, dynamic>.from(
        result["body"],
      );
    }

    return {
      "status": "error",
      "message": result["body"]["detail"] ?? "Failed to save attendance",
    };
  }

  //////////////////////////////////////////////////////
  /// CHECK ATTENDANCE EXISTS
  /// Department-aware
  //////////////////////////////////////////////////////

  static Future<bool> isAttendanceMarked({
    required String department,
    required String semester,
    required String section,
    required String subject,
    required String date,
  }) async {
    try {
      // ------------------------------------------------
      // Validate required values
      // ------------------------------------------------
      if (department.trim().isEmpty ||
          semester.trim().isEmpty ||
          section.trim().isEmpty ||
          subject.trim().isEmpty ||
          date.trim().isEmpty) {
        print(
          "⚠️ Attendance check skipped: "
          "missing department/semester/section/subject/date",
        );
        return false;
      }

      // ------------------------------------------------
      // Check attendance from cloud/backend
      // ------------------------------------------------
      final data = await _safeGet(
        "/attendance-exists"
        "?department="
        "${Uri.encodeComponent(department.trim())}"
        "&semester="
        "${Uri.encodeComponent(semester.trim())}"
        "&section="
        "${Uri.encodeComponent(section.trim())}"
        "&subject="
        "${Uri.encodeComponent(subject.trim())}"
        "&date="
        "${Uri.encodeComponent(date.trim())}",
      );

      // ------------------------------------------------
      // Server unavailable / no response
      // ------------------------------------------------
      if (data == null) {
        print(
          "⚠️ Attendance check failed: "
          "server returned no data",
        );
        return false;
      }

      // ------------------------------------------------
      // Read backend response
      // ------------------------------------------------
      final exists = data["exists"] == true;

      // ------------------------------------------------
      // Debug information
      // ------------------------------------------------
      print(
        "🔎 Attendance Exists Check → "
        "Department=$department | "
        "Semester=$semester | "
        "Section=$section | "
        "Subject=$subject | "
        "Date=$date | "
        "Exists=$exists",
      );

      return exists;
    } catch (e) {
      // ------------------------------------------------
      // Attendance check must never crash the screen
      // ------------------------------------------------
      print(
        "❌ Attendance exists check error: $e",
      );

      return false;
    }
  }

  //////////////////////////////////////////////////////
  /// GET SAVED ATTENDANCE
  ///
  /// Loads attendance already saved on the server for
  /// the requested department + semester + month/year
  /// + subject.
  ///
  /// The dashboard filters the returned rows again by
  /// exact date and section before displaying them.
  //////////////////////////////////////////////////////

  static Future<List<Map<String, dynamic>>> getAttendance({
    required String department,
    required String semester,
    required int month,
    required int year,
    required String subject,
  }) async {
    try {
      // ------------------------------------------------
      // Validate required values
      // ------------------------------------------------
      if (department.trim().isEmpty ||
          semester.trim().isEmpty ||
          subject.trim().isEmpty ||
          month < 1 ||
          month > 12 ||
          year < 2000) {
        print(
          "⚠️ GET ATTENDANCE skipped: "
          "invalid department/semester/month/year/subject",
        );
        return [];
      }

      // ------------------------------------------------
      // Request saved attendance from backend
      // ------------------------------------------------
      final data = await _safeGet(
        "/attendance"
        "?department=${Uri.encodeComponent(department.trim())}"
        "&semester=${Uri.encodeComponent(semester.trim())}"
        "&month=$month"
        "&year=$year"
        "&subject=${Uri.encodeComponent(subject.trim())}",
      );

      // ------------------------------------------------
      // Server unavailable
      // ------------------------------------------------
      if (data == null) {
        print(
          "⚠️ GET ATTENDANCE failed: "
          "server returned no data",
        );
        return [];
      }

      // ------------------------------------------------
      // Backend returns a JSON list
      // ------------------------------------------------
      if (data is List) {
        final result = <Map<String, dynamic>>[];

        for (final item in data) {
          if (item is Map) {
            result.add(
              Map<String, dynamic>.from(item),
            );
          }
        }

        print(
          "📥 ATTENDANCE LOADED → "
          "Department=$department | "
          "Semester=$semester | "
          "Month=$month | "
          "Year=$year | "
          "Subject=$subject | "
          "Rows=${result.length}",
        );

        return result;
      }

      // ------------------------------------------------
      // Unexpected response
      // ------------------------------------------------
      print(
        "⚠️ GET ATTENDANCE unexpected response: "
        "${data.runtimeType}",
      );

      return [];
    } catch (e) {
      print(
        "❌ getAttendance error: $e",
      );
      return [];
    }
  }

  //////////////////////////////////////////////////////
  /// INITIAL CLOUD SYNC
  //////////////////////////////////////////////////////

  static Future<void> initialCloudSync() async {
    try {
      await getDepartments();
    } catch (_) {}
  }

  //////////////////////////////////////////////////////
  /// LOGOUT
  //////////////////////////////////////////////////////

  static Future<void> logout() async {
    currentUser = null;
    currentRole = null;
    token = null;
    currentFacultyId = null;

    currentFacultyName = null;
    currentFacultyDesignation = null;
    currentFacultyDepartment = null;

    final prefs = await SharedPreferences.getInstance();

    await prefs.clear();
  }
}
