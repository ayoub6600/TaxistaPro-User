part of '../drop_loc_select.dart';

// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

extension _DropLocationSections1 on _DropLocationView {
  Future<void> _confirmPlace() async {
    final address = dropAddressConfirmation, from = widget.from;
    if (address.isEmpty || _isMapMoving) return;
    if (widget.selectingPickup) return Navigator.pop(context, (address: address, at: _center));

    final pickups = addressList.where((element) => element.type == 'pickup');
    if (from != 0 && !isOutStation && pickups.isNotEmpty && !await destinationAllowed(context, pickups.first.latlng, _center)) return;
    if (!mounted) return;

    if (from != null && choosenTransportType == 0) {
      if (from == 'favourite') {
        setState(() {
          _isLoading = true;
          favSelectedAddress = address;
          favLat = _center.latitude;
          favLng = _center.longitude;
        });
        await addFavLocation(favLat, favLng, favSelectedAddress, widget.favName);
        valueNotifierHome.incrementNotifier();
      } else if (from == 'add stop') {
        // the new stop goes before the last one (the destination)
        addressList.insert(addressList.length - 1,
            AddressList(id: '${addressList.length + 1}', type: 'drop', address: address, latlng: _center, name: '', number: '', pickup: false));
      } else {
        addressList[from]
          ..name = ''
          ..number = ''
          ..address = address
          ..latlng = _center
          ..instructions = null;
      }
      if (mounted) Navigator.pop(context, true);
      return;
    }

    if (from == null) {
      final drop = addressList.where((element) => element.type == 'drop').firstOrNull;
      if (drop == null) {
        addressList.add(AddressList(id: '${addressList.length + 1}', type: 'drop', address: address, latlng: _center, pickup: false));
      } else {
        drop
          ..address = address
          ..latlng = _center;
      }
    }
    _rememberDestination();
    if (choosenTransportType == 1) {
      setState(() => _getDropDetails = true);
      return;
    }
    if (addressList.length < 2) return;
    ismulitipleride = false;
    if (widget.returnSelectionOnly) return Navigator.pop(context, true);
    await Navigator.pushReplacement(context, smoothPageRoute(builder: (_) => BookingConfirmation()));
  }

  /// the last four destinations, offered again on the home screen
  void _rememberDestination() {
    final drop = addressList.where((element) => element.type == 'drop').firstOrNull;
    if (drop == null || recentSearchesList.any((e) => e is Map && '${e['address']}' == drop.address)) return;
    if (recentSearchesList.length > 3) recentSearchesList.removeAt(0);
    polyline.clear();
    recentSearchesList.add({
      'address': drop.address,
      'id': drop.id,
      'type': drop.type,
      'pickup': drop.pickup,
      'latlng': [drop.latlng.latitude, drop.latlng.longitude],
    });
    pref.setString('recentsearch', jsonEncode(recentSearchesList));
  }

  Widget _dropAddressSheet(Size media) {
    return Positioned(
        bottom: 0 + MediaQuery.of(context).viewInsets.bottom,
        child: (_getDropDetails == false)
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: _TaxistaMapControl(
                      icon: Icons.my_location_rounded,
                      semanticLabel: languageDirection == 'rtl' ? 'موقعي الحالي' : 'Current location',
                      onTap: () async {
                        if (locationAllowed == true) {
                          final target = currentLocation ?? center;
                          if (mapType == 'google') {
                            _controller?.animateCamera(CameraUpdate.newLatLngZoom(target, 18.0));
                          } else {
                            _fmController.move(
                              fmlt.LatLng(target.latitude, target.longitude),
                              18,
                            );
                          }
                          center = target;
                          _centerLocation = target;
                        } else {
                          if (serviceEnabled == true) {
                            setState(() {
                              _locationDenied = true;
                            });
                          } else {
                            // await location.requestService();
                            await geolocs.Geolocator.getCurrentPosition(desiredAccuracy: geolocs.LocationAccuracy.low);
                            if (await geolocs.GeolocatorPlatform.instance.isLocationServiceEnabled()) {
                              setState(() {
                                _locationDenied = true;
                              });
                            }
                          }
                        }
                      },
                    ),
                  ),
                  const SizedBox(height: 18),
                  Container(
                    width: media.width,
                    padding: EdgeInsets.fromLTRB(
                      20,
                      12,
                      20,
                      14 + MediaQuery.paddingOf(context).bottom,
                    ),
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(30),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Color(0x260C274D),
                          blurRadius: 34,
                          offset: Offset(0, -10),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        Container(
                          width: 44,
                          height: 5,
                          decoration: BoxDecoration(
                            color: const Color(0xFFD7DEE8),
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          (widget.selectingPickup || widget.from == 0)
                              ? (languageDirection == 'rtl' ? 'وين تبي الكابتن يجيك؟' : 'Where should the captain come?')
                              : (languageDirection == 'rtl'
                                  ? 'ثبّت وجهتك على الخريطة'
                                  : 'Pin your destination on the map'),
                          textAlign: TextAlign.center,
                          style: GoogleFonts.notoSans(
                            fontSize: 21.sp,
                            fontWeight: FontWeight.w800,
                            color: _pickerInk,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          (widget.selectingPickup || widget.from == 0)
                              ? widget.pickupNote ??
                                  (languageDirection == 'rtl'
                                      ? 'حرّك الخريطة لين تجي العلامة على المكان اللي تستناه فيه'
                                      : 'Move the map until the pin is where you will wait')
                              : (languageDirection == 'rtl'
                                  ? 'حرّك الخريطة حتى يكون المؤشر فوق المكان المطلوب'
                                  : 'Move the map until the pin is over the requested place'),
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.notoSans(
                            fontSize: 12.sp,
                            height: 1.45,
                            fontWeight: FontWeight.w500,
                            color: _pickerMuted,
                          ),
                        ),
                        const SizedBox(height: 16),
                        _TaxistaSelectedAddress(
                          address: dropAddressConfirmation,
                          rtl: languageDirection == 'rtl',
                          selectingPickup: widget.selectingPickup || widget.from == 0,
                          canFavorite:
                              dropAddressConfirmation.isNotEmpty && favAddress.length < 4 && widget.from != 'favourite',
                          isFavorite: favAddress.any(
                            (element) => element['pick_address'] == dropAddressConfirmation,
                          ),
                          onFavorite: () {
                            if (dropAddressConfirmation.isEmpty) {
                              return;
                            }
                            if (favAddress
                                .where((element) => element['pick_address'] == dropAddressConfirmation)
                                .isNotEmpty) {
                              return;
                            }
                            setState(() {
                              favSelectedAddress = dropAddressConfirmation;
                              favLat = _center.latitude;
                              favLng = _center.longitude;
                              favAddressAdd = true;
                            });
                          },
                        ),
                        const SizedBox(height: 16),
                        Button(
                            onTap: _confirmPlace,
                            text: (widget.selectingPickup || widget.from == 0)
                                ? (languageDirection == 'rtl' ? 'يجيني هنا' : 'Come here')
                                : languages[choosenLanguage]['text_confirm'],
                            width: double.infinity,
                            height: 56.0,
                            backgroundcolor: _pickerBlue,
                            fontweight: FontWeight.w800)
                      ],
                    ),
                  ),
                ],
              )
            : Container(
                height: media.height * 1,
                color: Colors.transparent.withOpacity(0.1),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Container(
                      color: page,
                      width: media.width * 1,
                      padding: EdgeInsets.all(media.width * 0.05),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: media.width * 0.9,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  (widget.from.toString() != '1')
                                      ? languages[choosenLanguage]['text_give_buyerdata']
                                      : languages[choosenLanguage]['text_give_userdata'],
                                  style: GoogleFonts.notoSans(
                                      color: textColor, fontSize: media.width * sixteen, fontWeight: FontWeight.w600),
                                ),
                                InkWell(
                                    onTap: () async {
                                      var nav = await Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                              builder: (context) => const PickContact(
                                                    from: '2',
                                                  )));
                                      if (nav) {
                                        setState(() {
                                          buyerName.text = pickedName;
                                          buyerNumber.text = pickedNumber;
                                        });
                                      }
                                    },
                                    child: Icon(Icons.contact_page_rounded, color: textColor))
                              ],
                            ),
                          ),
                          SizedBox(
                            height: media.width * 0.025,
                          ),
                          InkWell(
                            onTap: () {
                              setState(() {
                                useMyDetails = !useMyDetails;
                                if (useMyDetails == true) {
                                  buyerName.text = userDetails['name'].toString();
                                  buyerNumber.text = userDetails['mobile'].toString();
                                } else {
                                  buyerName.text = '';
                                  buyerNumber.text = '';
                                }
                              });
                            },
                            child: Row(
                              children: [
                                Container(
                                  alignment: Alignment.center,
                                  height: media.width * 0.05,
                                  width: media.width * 0.05,
                                  decoration: BoxDecoration(border: Border.all(color: textColor)),
                                  child: useMyDetails
                                      ? Icon(
                                          Icons.done,
                                          size: media.width * 0.04,
                                          color: textColor,
                                        )
                                      : Container(),
                                ),
                                SizedBox(
                                  width: media.width * 0.025,
                                ),
                                MyText(
                                    text: languages[choosenLanguage]['text_use_my_name_number'],
                                    size: media.width * twelve)
                              ],
                            ),
                          ),
                          SizedBox(
                            height: media.width * 0.025,
                          ),
                          Container(
                            padding: EdgeInsets.fromLTRB(
                                media.width * 0.03,
                                (languageDirection == 'rtl') ? media.width * 0.04 : 0,
                                media.width * 0.03,
                                media.width * 0.01),
                            height: media.width * 0.1,
                            width: media.width * 0.9,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                                border: Border.all(
                                  color: Colors.grey,
                                  width: 1.5,
                                ),
                                borderRadius: BorderRadius.circular(media.width * 0.02),
                                color: page),
                            child: TextField(
                              onChanged: (val) {
                                setState(() {});
                              },
                              controller: buyerName,
                              readOnly: (useMyDetails) ? true : false,
                              decoration: InputDecoration(
                                border: InputBorder.none,
                                hintText: languages[choosenLanguage]['text_name'],
                                hintStyle: GoogleFonts.notoSans(
                                    color: textColor.withOpacity(0.3), fontSize: media.width * twelve),
                              ),
                              textAlignVertical: TextAlignVertical.center,
                              style: GoogleFonts.notoSans(color: textColor, fontSize: media.width * twelve),
                            ),
                          ),
                          SizedBox(
                            height: media.width * 0.025,
                          ),
                          Container(
                            padding: EdgeInsets.fromLTRB(
                                media.width * 0.03,
                                (languageDirection == 'rtl') ? media.width * 0.04 : 0,
                                media.width * 0.03,
                                media.width * 0.01),
                            height: media.width * 0.1,
                            width: media.width * 0.9,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                                border: Border.all(
                                  color: Colors.grey,
                                  width: 1.5,
                                ),
                                borderRadius: BorderRadius.circular(media.width * 0.02),
                                color: page),
                            child: TextField(
                              onChanged: (val) {
                                setState(() {});
                              },
                              controller: buyerNumber,
                              keyboardType: TextInputType.number,
                              readOnly: (useMyDetails) ? true : false,
                              decoration: InputDecoration(
                                border: InputBorder.none,
                                counterText: '',
                                hintText: languages[choosenLanguage]['text_givenumber'],
                                hintStyle: GoogleFonts.notoSans(
                                    color: textColor.withOpacity(0.3), fontSize: media.width * twelve),
                              ),
                              textAlignVertical: TextAlignVertical.center,
                              style: GoogleFonts.notoSans(color: textColor, fontSize: media.width * twelve),
                              maxLength: 20,
                            ),
                          ),
                          SizedBox(
                            height: media.width * 0.025,
                          ),
                          Container(
                            padding: EdgeInsets.fromLTRB(
                                media.width * 0.03,
                                (languageDirection == 'rtl') ? media.width * 0.04 : 0,
                                media.width * 0.03,
                                media.width * 0.01),
                            // height: media.width * 0.1,
                            width: media.width * 0.9,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                                border: Border.all(
                                  color: Colors.grey,
                                  width: 1.5,
                                ),
                                borderRadius: BorderRadius.circular(media.width * 0.02),
                                color: page),
                            child: TextField(
                              controller: instructions,
                              decoration: InputDecoration(
                                border: InputBorder.none,
                                counterText: '',
                                hintText: languages[choosenLanguage]['text_instructions'],
                                hintStyle: GoogleFonts.notoSans(
                                    color: textColor.withOpacity(0.3), fontSize: media.width * twelve),
                              ),
                              textAlignVertical: TextAlignVertical.center,
                              style: GoogleFonts.notoSans(color: textColor, fontSize: media.width * twelve),
                              maxLines: 4,
                              minLines: 2,
                            ),
                          ),
                          SizedBox(
                            height: media.width * 0.03,
                          ),
                          Button(
                            onTap: () async {
                              if (widget.from != null && widget.from != 'add stop') {
                                addressList[widget.from].name = buyerName.text;
                                addressList[widget.from].number = buyerNumber.text;
                                addressList[widget.from].address = dropAddressConfirmation;
                                addressList[widget.from].latlng = _center;
                                addressList[widget.from].instructions =
                                    (instructions.text.isNotEmpty) ? instructions.text : null;
                              } else if (widget.from == 'add stop' &&
                                  buyerName.text.isNotEmpty &&
                                  buyerNumber.text.isNotEmpty) {
                                var address = addressList[addressList.length - 1].address;
                                var type = addressList[addressList.length - 1].type;
                                var name = addressList[addressList.length - 1].name;
                                var number = addressList[addressList.length - 1].number;
                                var instruction = addressList[addressList.length - 1].instructions;
                                var pickup = addressList[addressList.length - 1].pickup;
                                var id = addressList[addressList.length - 1].id;
                                var latlng = addressList[addressList.length - 1].latlng;

                                addressList[addressList.length - 1].id = (addressList.length + 1).toString();
                                addressList[addressList.length - 1].type = 'drop';
                                addressList[addressList.length - 1].address = dropAddressConfirmation;
                                addressList[addressList.length - 1].latlng = _center;
                                addressList[addressList.length - 1].name = buyerName.text;
                                addressList[addressList.length - 1].number = buyerNumber.text;
                                addressList[addressList.length - 1].instructions =
                                    (instructions.text.isNotEmpty) ? instructions.text : null;
                                addressList[addressList.length - 1].pickup = false;

                                addressList.add(AddressList(
                                    id: id,
                                    type: type,
                                    address: address,
                                    latlng: latlng,
                                    name: name,
                                    number: number,
                                    instructions: instruction,
                                    pickup: pickup));
                              } else if (widget.from == null) {
                                if (buyerName.text.isNotEmpty && buyerNumber.text.isNotEmpty) {
                                  addressList.firstWhere((e) => e.type == 'pickup').name = userDetails['name'];
                                  addressList.firstWhere((e) => e.type == 'pickup').number = userDetails['mobile'];
                                  addressList.firstWhere((e) => e.type == 'drop').name = buyerName.text;
                                  addressList.firstWhere((e) => e.type == 'drop').number = buyerNumber.text;
                                  addressList.firstWhere((e) => e.type == 'drop').instructions =
                                      (instructions.text.isNotEmpty) ? instructions.text : null;
                                }
                              }

                              if (addressList.length >= 2 &&
                                  buyerName.text.isNotEmpty &&
                                  buyerNumber.text.isNotEmpty &&
                                  widget.from == null) {
                                ismulitipleride = false;

                                Navigator.pushReplacement(
                                  context,
                                  smoothPageRoute(
                                    builder: (_) => BookingConfirmation(),
                                  ),
                                );
                              } else if (addressList.length >= 2 &&
                                  buyerName.text.isNotEmpty &&
                                  buyerNumber.text.isNotEmpty &&
                                  widget.from != null) {
                                Navigator.pop(context, true);
                              } else if (addressList.length == 1 &&
                                  widget.from.toString() == '1' &&
                                  buyerName.text.isNotEmpty &&
                                  buyerNumber.text.isNotEmpty &&
                                  widget.from != null) {
                                Navigator.pop(context, true);
                              }
                            },
                            text: languages[choosenLanguage]['text_confirm'],
                            color: (buyerName.text.isNotEmpty && buyerNumber.text.isNotEmpty)
                                // ? buttonColor
                                ? Colors.black
                                : Colors.grey,
                            borcolor: (buyerName.text.isNotEmpty && buyerNumber.text.isNotEmpty)
                                // ? buttonColor
                                ? Colors.black
                                : Colors.grey,
                          )
                        ],
                      ),
                    ),
                  ],
                ),
              ));
  }
}
