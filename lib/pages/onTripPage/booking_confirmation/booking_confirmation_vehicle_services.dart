part of '../booking_confirmation.dart';

mixin _BookingConfirmationVehicleServices
    on State<BookingConfirmation>, _BookingConfirmationController {
  double vehicleSelectionSheetHeight(Size media) {
    // Service cards already scroll inside VehicleServicesSection. Keep the
    // sheet below the middle so the city map remains useful above it.
    return media.height * 0.62;
  }

  double bookingSheetHeight(Size media) {
    if (!bottomChooseMethod && widget.type != 1) {
      return _ontripBottom
          ? media.height * 0.90
          : vehicleSelectionSheetHeight(media);
    }
    if (!bottomChooseMethod && widget.type == 1) {
      return media.height * 0.60;
    }
    return media.height * 0.90;
  }

  Map<int, dynamic> uniqueServices(List services) {
    final result = <int, dynamic>{};
    final seen = <String>{};

    for (final entry in services.asMap().entries) {
      final service = entry.value as Map;
      final isRentalPackage = service['typesWithPrice'] != null;
      final key = isRentalPackage
          ? '${service['id']}:${service['package_name']}'
          : [
              service['name']?.toString().trim().toLowerCase(),
              service['total'] ?? service['min_price'],
              service['transport_type'],
            ].join(':');
      if (seen.add(key)) result[entry.key] = entry.value;
    }

    final ordered = result.entries.toList();
    int priority(dynamic service) {
      if (service is! Map) return 2;
      final name = (service['name'] ?? service['service_name'] ?? '')
          .toString()
          .trim()
          .toLowerCase();
      if (name.contains('عادي') ||
          name.contains('normal') ||
          name.contains('standard')) {
        return 0;
      }
      if (name.contains('اقتصادي') ||
          name.contains('economy') ||
          name.contains('economic')) {
        return 1;
      }
      return 2;
    }

    ordered.sort((a, b) {
      final byPriority = priority(a.value).compareTo(priority(b.value));
      return byPriority != 0 ? byPriority : a.key.compareTo(b.key);
    });
    return Map<int, dynamic>.fromEntries(ordered);
  }

  /// «تاكسيستا مفاوضة» booked now: the place of «قبول تلقائي لو كابتن قبل سعري»
  bool _offerNow(int index) {
    if (confirmRideLater == true || isOutStation || widget.type != null || choosenTransportType != 0) return false;
    try {
      return RidePricingMode.fromService(etaDetails[index] as Map) == RidePricingMode.riderOffer;
    } catch (_) {
      return false;
    }
  }

  /// a service from the row that scrolls: chosen like a card (the women's «قريبًا» asks to be told instead)
  void pickStripService(BuildContext context, int index) {
    if (WomenRide.isSoon(etaDetails[index])) {
      WomenSoon.show(context, Map<String, dynamic>.from(etaDetails[index] as Map)).then((_) {
        if (mounted) setState(() {});
      });
      return;
    }
    setState(() => choosenVehicle = index);
    myMarker.removeWhere((marker) => marker.markerId.toString().contains('car'));
  }

  Widget buildVehicleServiceOption({
    required BuildContext context,
    required Query driverQuery,
    required Size media,
    required int index,
    required bool isOneWay,
    required dynamic bookingType,
  }) {
    return StreamBuilder<DatabaseEvent>(
      stream: nearbyDriversStream(driverQuery),
      builder: (context, snapshot) {
        _updateArrivalEstimate(snapshot.data, index);

        return Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () {
                // «تاكسيستا نسائي قريبًا»: «بلّغني», never selected for a booking
                if (WomenRide.isSoon(etaDetails[index])) {
                  WomenSoon.show(context, Map<String, dynamic>.from(etaDetails[index] as Map)).then((_) {
                    if (mounted) setState(() {});
                  });
                  return;
                }
                if (choosenVehicle != index) {
                  setState(() => choosenVehicle = index);
                  myMarker.removeWhere(
                    (marker) => marker.markerId.toString().contains('car'),
                  );
                  return;
                }

                showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => VehicleInfoBottomSheet(
                    i: index,
                    width: media.width,
                    isOneway: isOneWay,
                    type: bookingType,
                  ),
                );
              },
              child: withServiceGift(index, (gift) => VehicleServiceCard(
                gift: gift,
                autoAccept: choosenVehicle == index && _offerNow(index),
                service: () {
                  final service =
                      Map<String, dynamic>.from(etaDetails[index] as Map);
                  if (confirmRideLater &&
                      widget.type == null &&
                      choosenTransportType == 0 &&
                      service['scheduled_total'] is num) {
                    service['total'] = service['scheduled_total'];
                    service['has_discount'] =
                        service['scheduled_discounted_total'] is num;
                    if (service['scheduled_discounted_total'] is num) {
                      service['discounted_totel'] =
                          service['scheduled_discounted_total'];
                    }
                  }
                  if (WomenRide.isSoon(service) && WomenSoon.notified(service)) service['soon_notify'] = true;
                  // Use only the server's first-ride gift quote for display.
                  // Keep the canonical fare/quote untouched in etaDetails so
                  // booking still sends the original fare to backend validation.
                  if (service['signup_bonus_available'] == true &&
                      service['signup_bonus_amount'] is num) {
                    final fareBeforeGift = double.tryParse(
                          (service['has_discount'] == true
                                      ? service['discounted_totel']
                                      : service['total'])
                                  ?.toString() ??
                              '',
                        ) ??
                        0;
                    final gift = min(
                      fareBeforeGift,
                      (service['signup_bonus_amount'] as num).toDouble(),
                    );
                    if (gift > 0) {
                      service['automatic_gift_fare_before'] = fareBeforeGift;
                      service['signup_bonus_payable'] =
                          max(0, fareBeforeGift - gift);
                      service['has_discount'] = true;
                      service['discounted_totel'] =
                          service['signup_bonus_payable'];
                      service['automatic_gift_discount'] = gift;
                    }
                  }
                  return service;
                }(),
                selected: choosenVehicle == index,
                arrivalText: _localizedArrivalEstimate(
                    minutes[etaDetails[index]['type_id']]?.toString() ?? ''),
                offerFareLabel: languages[choosenLanguage]
                    ['text_offer_your_fare'],
                fairFare: canAdjustSelectedFare(index)
                    ? fairFareForService(index)
                    : null,
                chosenFare: canAdjustSelectedFare(index)
                    ? chosenFareForService(index)
                    : null,
                minimumFare: canAdjustSelectedFare(index)
                    ? minimumFareForService(index)
                    : null,
                maximumFare: canAdjustSelectedFare(index)
                    ? maximumFareForService(index)
                    : null,
                onFareStep: canAdjustSelectedFare(index)
                    ? (direction) => changeFareOffer(index, direction)
                    : null,
                isArabic: choosenLanguage == 'ar',
                priorBalanceLine: choosenVehicle == index ? bookingPriorBalance(index)?.priceAddOn : null,
              )),
            ));
      },
    );
  }

  void _updateArrivalEstimate(DatabaseEvent? event, int index) {
    final serviceType = etaDetails[index]['type_id'];
    minutes[serviceType] = '';
    if (event == null || addressList.isEmpty) return;

    final pickup =
        addressList.firstWhere((address) => address.type == 'pickup');
    final distances = <double>[];

    for (final snapshot in event.snapshot.children) {
      final driver = snapshot.value;
      if (driver is! Map || !_supportsService(driver, serviceType)) continue;

      final updatedAt = driver['updated_at'];
      final location = driver['l'];
      if (updatedAt is! int || location is! List || location.length < 2) {
        continue;
      }
      if (DateTime.now()
              .difference(DateTime.fromMillisecondsSinceEpoch(updatedAt))
              .inMinutes >
          2) {
        continue;
      }

      final distance = calculateDistance(
        pickup.latlng.latitude,
        pickup.latlng.longitude,
        (location[0] as num).toDouble(),
        (location[1] as num).toDouble(),
      );
      distances.add(distance / 1000);
    }

    if (distances.isEmpty) return;
    minutes[serviceType] = _arrivalLabel(distances.reduce(min));
  }

  bool _supportsService(Map driver, dynamic serviceType) {
    if (driver['is_active'] != 1 || driver['is_available'] != true) {
      return false;
    }
    final supportedTypes = driver['vehicle_types'];
    return (supportedTypes is List && supportedTypes.contains(serviceType)) ||
        driver['vehicle_type'] == serviceType;
  }

  String _arrivalLabel(double distanceKm) {
    if (distanceKm <= 1) return '2 mins';
    if (distanceKm <= 3) return '5 mins';
    if (distanceKm <= 5) return '8 mins';
    if (distanceKm <= 7) return '11 mins';
    if (distanceKm <= 10) return '14 mins';
    return '15 mins';
  }

  String _localizedArrivalEstimate(String estimate) {
    if (estimate.isEmpty) return '';
    if (choosenLanguage != 'ar') return 'Nearest $estimate';
    final value = RegExp(r'\d+').firstMatch(estimate)?.group(0);
    return value == null ? '' : 'الأقرب $value د';
  }
}
