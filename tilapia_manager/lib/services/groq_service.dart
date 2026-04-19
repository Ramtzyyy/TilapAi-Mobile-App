import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:cloud_firestore/cloud_firestore.dart';

class GroqService {
  static String? _cachedApiKey;

  Future<void> validateConfiguration() async {
    final key = await _getApiKey();
    if (!key.startsWith('gsk_')) {
      throw Exception('Invalid Groq API key format in config/groq/api_key.');
    }
  }

  Future<String> _getApiKey() async {
    if (_cachedApiKey != null) {
      return _cachedApiKey!;
    }

    final doc = await FirebaseFirestore.instance
        .collection('config')
        .doc('groq')
        .get();

    if (!doc.exists) {
      throw Exception('Missing Firestore config/groq document.');
    }

    final key = (doc.data()?['api_key'] as String?)?.trim();
    if (key == null || key.isEmpty) {
      throw Exception('Missing api_key field in config/groq.');
    }

    _cachedApiKey = key;
    return _cachedApiKey!;
  }

  Future<String> analyze(String prompt) async {
    final apiKey = await _getApiKey();

    final response = await http
        .post(
          Uri.parse('https://api.groq.com/openai/v1/chat/completions'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $apiKey',
          },
          body: jsonEncode({
            'model': 'llama3-8b-8192',
            'messages': [
              {
                'role': 'system',
                'content': '''You are an expert tilapia farm analyst.
Analyze the data and give clear actionable insights about
fish health, water quality, and farm performance.
Be concise and practical.'''
              },
              {
                'role': 'user',
                'content': prompt,
              }
            ],
            'max_tokens': 1024,
          }),
        )
        .timeout(const Duration(seconds: 25));

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      final content = data['choices']?[0]?['message']?['content'];
      if (content is String && content.trim().isNotEmpty) {
        return content;
      }
      throw Exception('Groq returned an empty response.');
    } else {
      throw Exception(
        'Groq error: ${response.statusCode} ${response.body.length > 180 ? response.body.substring(0, 180) : response.body}',
      );
    }
  }
}