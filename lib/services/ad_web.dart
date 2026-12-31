import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'ad_block.dart';

/// iPad chặn bằng bộ lọc của hệ thống; Android chặn trong shouldInterceptRequest.
List<ContentBlocker> adContentBlockers(AdBlock ads) => defaultTargetPlatform != TargetPlatform.iOS
    ? const []
    : [
        for (final h in ads.core)
          ContentBlocker(
            trigger: ContentBlockerTrigger(urlFilter: '^https?://([^/]*\\.)?${h.replaceAll('.', '\\.')}[/:]', loadType: [ContentBlockerTriggerLoadType.THIRD_PARTY]),
            action: ContentBlockerAction(type: ContentBlockerActionType.BLOCK),
          ),
      ];

WebResourceResponse blockedResponse() => WebResourceResponse(contentType: 'text/plain', statusCode: 403, reasonPhrase: 'Blocked', data: Uint8List(0));
