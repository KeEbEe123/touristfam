import 'dart:convert';

class SOSMessage {
  final String id;
  final String src;
  final int ttl;
  final String body;
  final bool ack;

  SOSMessage({
    required this.id,
    required this.src,
    required this.ttl,
    required this.body,
    required this.ack,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'src': src,
    'ttl': ttl,
    'body': body,
    'ack': ack,
  };

  static SOSMessage fromJson(String str) {
    final json = jsonDecode(str);
    return SOSMessage(
      id: json['id'],
      src: json['src'],
      ttl: json['ttl'],
      body: json['body'],
      ack: json['ack'],
    );
  }

  SOSMessage copyWith({
    String? id,
    String? src,
    int? ttl,
    String? body,
    bool? ack,
  }) {
    return SOSMessage(
      id: id ?? this.id,
      src: src ?? this.src,
      ttl: ttl ?? this.ttl,
      body: body ?? this.body,
      ack: ack ?? this.ack,
    );
  }
}
