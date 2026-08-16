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

  static String? currentUser;
  static String? currentRole;
  static String? token;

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

    if (currentUser?.trim().isEmpty ?? true) currentUser = null;
    if (currentRole?.trim().isEmpty ?? true) currentRole = null;
    if (token?.trim().isEmpty ?? true) token = null;
  }

  //////////////////////////////////////////////////////
  /// SAVE SESSION
  //////////////////////////////////////////////////////

  static Future<void> _saveSession() async {
    final prefs = await SharedPreferences.getInstance();

    await prefs.setString("user", currentUser ?? "");
    await prefs.setString("role", currentRole ?? "");
    await prefs.setString("token", token ?? "");
  }

  //////////////////////////////////////////////////////
  /// SAFE GET (Cloud First, No Permanent Switch)
  //////////////////////////////////////////////////////

  static Future<dynamic> _safeGet(String endpoint) async {
    // 1️⃣ Try Cloud
    try {
      final url = Uri.parse("$cloudUrl$endpoint");

      final res = await http.get(url, headers: headers).timeout(requestTimeout);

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

        final res =
            await http.get(url, headers: headers).timeout(requestTimeout);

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
      "body": {"detail": "Server unreachable"}
    };
  }

  //////////////////////////////////////////////////////
  /// LOGIN
  //////////////////////////////////////////////////////

  static Future<Map<String, dynamic>> login(
      String username, String password) async {
    final result = await _safePost("/login", {
      "username": username,
      "password": password,
    });

    if (result["http_status"] == 200) {
      currentUser = result["body"]["username"]?.toString();
      currentRole = result["body"]["role"]?.toString();
      token = result["body"]["token"]?.toString();

      await _saveSession();
      return {"success": true};
    }

    return {
      "success": false,
      "message": result["body"]["detail"] ?? "Login failed"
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
  /// GET SEMESTERS
  //////////////////////////////////////////////////////

  static Future<List<String>> getSemesters(String dept) async {
    final data =
        await _safeGet("/semesters?department=${Uri.encodeComponent(dept)}");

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
        "/subjects-by-date?department=${Uri.encodeComponent(department)}"
        "&semester=${Uri.encodeComponent(semester)}"
        "&date=$date");

    if (data == null) return [];
    return List<Map<String, dynamic>>.from(data);
  }

  //////////////////////////////////////////////////////
  /// GET STUDENTS
  //////////////////////////////////////////////////////

  static Future<List<Map<String, dynamic>>> getStudents({
    required String department,
    required String semester,
    required String section,
  }) async {
    final data =
        await _safeGet("/students?department=${Uri.encodeComponent(department)}"
            "&semester=${Uri.encodeComponent(semester)}"
            "&section=${Uri.encodeComponent(section)}");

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
    final result = await _safePost("/mark-attendance", {
      "department": department,
      "semester": semester,
      "section": section,
      "subject": subject,
      "date": date,
      "attendance": attendanceList,
    });

    if (result["http_status"] == 200) {
      return Map<String, dynamic>.from(result["body"]);
    }

    return {
      "status": "error",
      "message": result["body"]["detail"] ?? "Failed to save attendance"
    };
  }

  //////////////////////////////////////////////////////
  /// CHECK ATTENDANCE EXISTS
  //////////////////////////////////////////////////////

  static Future<bool> isAttendanceMarked({
    required String semester,
    required String section,
    required String subject,
    required String date,
  }) async {
    final data = await _safeGet(
        "/attendance-exists?semester=${Uri.encodeComponent(semester)}"
        "&section=${Uri.encodeComponent(section)}"
        "&subject=${Uri.encodeComponent(subject)}"
        "&date=$date");

    if (data == null) return false;
    return data["exists"] == true;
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

    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
  }
}
