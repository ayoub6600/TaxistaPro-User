part of '../drop_loc_select.dart';

// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

extension _DropLocationSearch on _DropLocationView {
  Widget _dropSearchPanel(Size media) {
    final shadow = [BoxShadow(color: _pickerInk.withValues(alpha: .13), blurRadius: 20, offset: const Offset(0, 8))];
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: ColoredBox(
        color: _found.isEmpty ? Colors.transparent : page,
        child: Padding(
          padding: EdgeInsets.fromLTRB(18, MediaQuery.paddingOf(context).top + 12, 18, 12),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(textDirection: TextDirection.ltr, children: [
              InkWell(
                onTap: () => _getDropDetails == false || choosenTransportType == 0 ? Navigator.pop(context) : setState(() => _getDropDetails = false),
                child: Container(
                  height: 54,
                  width: 54,
                  decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: shadow, color: Colors.white),
                  child: const Icon(Icons.arrow_back_rounded, color: _pickerInk, size: 27),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Container(
                  height: 54,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(boxShadow: shadow, color: Colors.white, borderRadius: BorderRadius.circular(27)),
                  child: TextField(
                    key: const ValueKey('map-search'),
                    controller: search,
                    decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search_rounded, color: _pickerBlue, size: 25),
                        contentPadding: const EdgeInsets.symmetric(vertical: 16),
                        border: InputBorder.none,
                        hintText: languages[choosenLanguage]['text_4lettersforautofill'],
                        hintStyle: GoogleFonts.notoSans(fontSize: 14, color: _pickerMuted)),
                    style: GoogleFonts.notoSans(color: _pickerInk, fontSize: 14, fontWeight: FontWeight.w600),
                    onChanged: _searchPlaces,
                  ),
                ),
              ),
            ]),
            if (_searchNote.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), boxShadow: shadow),
                child: Text(_searchNote, style: GoogleFonts.notoSans(color: _pickerInk, fontSize: 12.5, fontWeight: FontWeight.w600)),
              ),
            if (_found.isNotEmpty)
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: media.height * .42),
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(top: 10),
                  itemCount: _found.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final p = _found[i];
                    return ListTile(
                      key: ValueKey('map-place-${p.id}'),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                      onTap: () => _openFound(p),
                      leading: const Icon(Icons.location_on_rounded, color: _pickerBlue, size: 22),
                      title: Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.notoSans(fontSize: 13.5, color: textColor, fontWeight: FontWeight.w700)),
                      subtitle: p.subtitle.isEmpty
                          ? null
                          : Text(p.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.notoSans(fontSize: 11.5, color: _pickerMuted)),
                      trailing: _openingPlace == p.id ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2)) : null,
                    );
                  },
                ),
              ),
            // «نقاط لقاء معروفة» near him
            if (widget.selectingPickup && _found.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: PulsePickupPoints(around: () => _centerLocation, onSelect: (point, name) => _moveTo(point, 18)),
              ),
          ]),
        ),
      ),
    );
  }
}
