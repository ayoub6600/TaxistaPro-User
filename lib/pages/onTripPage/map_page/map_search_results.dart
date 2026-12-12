part of '../map_page.dart';

extension _MapSearchResults on _MapsState {
  Widget buildDestinationSearchResults(Size media) {
    if (_found.isEmpty) return const SizedBox.shrink();

    final suggestions = _found.take(6).toList(growable: false);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE7ECF3)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0F10213F),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          for (var index = 0; index < suggestions.length; index++) ...[
            if (index > 0) const Divider(height: 1, indent: 56, endIndent: 14),
            Material(
              color: Colors.transparent,
              child: InkWell(
                key: ValueKey('place-${suggestions[index].id}'),
                onTap: () => selectFoundPlace(suggestions[index]),
                borderRadius: BorderRadius.vertical(
                  top: index == 0 ? const Radius.circular(18) : Radius.zero,
                  bottom: index == suggestions.length - 1
                      ? const Radius.circular(18)
                      : Radius.zero,
                ),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: const Color(0xFF0873FF).withValues(alpha: .1),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: const Icon(
                          Icons.location_on_rounded,
                          color: Color(0xFF0873FF),
                          size: 19,
                        ),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(
                            suggestions[index].title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Color(0xFF10213F), fontSize: 13.5, height: 1.35, fontWeight: FontWeight.w700),
                          ),
                          if (suggestions[index].subtitle.isNotEmpty)
                            Text(
                              suggestions[index].subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Color(0xFF6B7A90), fontSize: 11.5, height: 1.35, fontWeight: FontWeight.w500),
                            ),
                        ]),
                      ),
                      if (_openingPlace == suggestions[index].id)
                        const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: Color(0xFF0873FF)))
                      else
                        const Icon(
                        Icons.north_west_rounded,
                        color: Color(0xFF9AA7B8),
                        size: 18,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
