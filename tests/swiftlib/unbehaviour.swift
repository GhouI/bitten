// Measurement conversions across every dimension Foundation has (length to
// fuel efficiency, electric units, information to yobibytes), arithmetic and
// descriptions; expected from the native toolchain.
import Foundation

func unbehaviourCases() -> [String] {
  var out: [String] = []
  func r(_ v: Double) -> String { return String(format: "%.9g", v) }
  let length = Measurement(value: 5, unit: UnitLength.kilometers)
  for u in [UnitLength.meters, .miles, .feet, .inches, .nauticalMiles, .lightyears, .astronomicalUnits, .yards, .centimeters, .fathoms, .furlongs, .parsecs] {
    out.append("length \(u.symbol): \(r(length.converted(to: u).value))")
  }
  let t = Measurement(value: 21.5, unit: UnitTemperature.celsius)
  for u in [UnitTemperature.fahrenheit, .kelvin, .celsius] { out.append("temp \(u.symbol): \(r(t.converted(to: u).value))") }
  let mass = Measurement(value: 2, unit: UnitMass.pounds)
  for u in [UnitMass.kilograms, .ounces, .stones, .grams, .carats, .metricTons, .shortTons, .slugs] { out.append("mass \(u.symbol): \(r(mass.converted(to: u).value))") }
  let speed = Measurement(value: 100, unit: UnitSpeed.kilometersPerHour)
  for u in [UnitSpeed.metersPerSecond, .milesPerHour, .knots] { out.append("speed \(u.symbol): \(r(speed.converted(to: u).value))") }
  let vol = Measurement(value: 1, unit: UnitVolume.gallons)
  for u in [UnitVolume.liters, .imperialGallons, .cups, .fluidOunces, .cubicInches, .milliliters, .tablespoons, .pints, .quarts, .bushels] { out.append("volume \(u.symbol): \(r(vol.converted(to: u).value))") }
  let e = Measurement(value: 1, unit: UnitEnergy.kilowattHours)
  for u in [UnitEnergy.joules, .calories, .kilocalories] { out.append("energy \(u.symbol): \(r(e.converted(to: u).value))") }
  let p = Measurement(value: 1, unit: UnitPressure.bars)
  for u in [UnitPressure.poundsForcePerSquareInch, .inchesOfMercury, .millimetersOfMercury, .hectopascals, .kilopascals] { out.append("pressure \(u.symbol): \(r(p.converted(to: u).value))") }
  let fe = Measurement(value: 8, unit: UnitFuelEfficiency.litersPer100Kilometers)
  for u in [UnitFuelEfficiency.milesPerGallon, .milesPerImperialGallon, .litersPer100Kilometers] { out.append("fuel \(u.symbol): \(r(fe.converted(to: u).value))") }
  let info = Measurement(value: 1, unit: UnitInformationStorage.gigabytes)
  for u in [UnitInformationStorage.megabytes, .gibibytes, .bits, .kibibytes, .terabits] { out.append("info \(u.symbol): \(r(info.converted(to: u).value))") }
  let angle = Measurement(value: 90, unit: UnitAngle.degrees)
  for u in [UnitAngle.radians, .gradians, .revolutions, .arcMinutes] { out.append("angle \(u.symbol): \(r(angle.converted(to: u).value))") }
  let dur = Measurement(value: 1.5, unit: UnitDuration.hours)
  for u in [UnitDuration.minutes, .seconds, .milliseconds] { out.append("duration \(u.symbol): \(r(dur.converted(to: u).value))") }
  let acc = Measurement(value: 1, unit: UnitAcceleration.gravity)
  out.append("acceleration: \(r(acc.converted(to: .metersPerSecondSquared).value))")
  let charge = Measurement(value: 2, unit: UnitElectricCharge.ampereHours)
  for u in [UnitElectricCharge.coulombs, .milliampereHours, .kiloampereHours] { out.append("charge \(u.symbol): \(r(charge.converted(to: u).value))") }
  out.append("current: \(r(Measurement(value: 3, unit: UnitElectricCurrent.milliamperes).converted(to: .amperes).value))")
  out.append("potential: \(r(Measurement(value: 3, unit: UnitElectricPotentialDifference.kilovolts).converted(to: .millivolts).value))")
  out.append("resistance: \(r(Measurement(value: 3, unit: UnitElectricResistance.megaohms).converted(to: .ohms).value))")
  out.append("illuminance: \(UnitIlluminance.lux.symbol) \(UnitDispersion.partsPerMillion.symbol)")
  out.append("concentration: \(r(Measurement(value: 90, unit: UnitConcentrationMass.milligramsPerDeciliter).converted(to: .gramsPerLiter).value)) \(r(Measurement(value: 5, unit: UnitConcentrationMass.millimolesPerLiter(withGramsPerMole: 180.16)).converted(to: .milligramsPerDeciliter).value))")
  let area = Measurement(value: 1, unit: UnitArea.acres)
  for u in [UnitArea.squareMeters, .ares, .hectares, .squareFeet, .squareMicrometers] { out.append("area \(u.symbol): \(r(area.converted(to: u).value))") }
  let power = Measurement(value: 1, unit: UnitPower.horsepower)
  for u in [UnitPower.watts, .kilowatts, .femtowatts, .terawatts] { out.append("power \(u.symbol): \(r(power.converted(to: u).value))") }
  let freq = Measurement(value: 2, unit: UnitFrequency.kilohertz)
  for u in [UnitFrequency.hertz, .nanohertz, .microhertz] { out.append("frequency \(u.symbol): \(r(freq.converted(to: u).value))") }
  let big = Measurement(value: 1, unit: UnitInformationStorage.yottabytes)
  for u in [UnitInformationStorage.zettabits, .yobibytes, .exbibits, .pebibytes, .tebibits, .mebibits, .kibibits, .petabits, .exabytes] { out.append("storage \(u.symbol): \(r(big.converted(to: u).value))") }
  let cube = Measurement(value: 1, unit: UnitVolume.cubicYards)
  for u in [UnitVolume.cubicMeters, .acreFeet, .megaliters, .cubicKilometers, .cubicMiles, .cubicDecimeters, .cubicMillimeters, .imperialTeaspoons, .imperialTablespoons, .imperialFluidOunces, .imperialPints, .imperialQuarts, .metricCups] { out.append("cube \(u.symbol): \(r(cube.converted(to: u).value))") }
  // arithmetic and comparison across units
  let a = Measurement(value: 1, unit: UnitLength.kilometers), b = Measurement(value: 500, unit: UnitLength.meters)
  out.append("sum: \(a + b) | diff: \(a - b) | scaled: \(a * 3) \(a / 4) | cmp: \(a > b) \(a == Measurement(value: 1000, unit: UnitLength.meters))")
  out.append("description: \(Measurement(value: 3.5, unit: UnitMass.kilograms)) \(Measurement(value: 72, unit: UnitTemperature.fahrenheit))")
  out.append("base: \(UnitLength.baseUnit().symbol) \(UnitTemperature.baseUnit().symbol) \(UnitSpeed.baseUnit().symbol) \(UnitMass.baseUnit().symbol)")
  let custom = UnitLength(symbol: "smoot", converter: UnitConverterLinear(coefficient: 1.7018))
  out.append("custom: \(r(Measurement(value: 364.4, unit: custom).converted(to: .meters).value))")
  return out
}

let expected_unbehaviour: [String] = [
  "length m: 5000",
  "length mi: 3.10686368",
  "length ft: 16404.1995",
  "length in: 196850.394",
  "length NM: 2.69978402",
  "length ly: 5.28485361e-13",
  "length ua: 3.34224599e-08",
  "length yd: 5468.06649",
  "length cm: 500000",
  "length ftm: 2734.03325",
  "length fur: 24.8548477",
  "length pc: 1.62022035e-13",
  "temp °F: 70.7",
  "temp K: 294.65",
  "temp °C: 21.5",
  "mass kg: 0.907184",
  "mass oz: 32",
  "mass st: 5.76088599",
  "mass g: 907.184",
  "mass ct: 4535.92",
  "mass t: 0.000907184",
  "mass ton: 0.000999998898",
  "mass slug: 0.0621618621",
  "speed m/s: 27.7778",
  "speed mph: 62.1371689",
  "speed kn: 53.9957702",
  "volume L: 3.78541",
  "volume gal Imperial: 0.832673792",
  "volume cup: 15.7725417",
  "volume fl oz: 128.000068",
  "volume in³: 230.999384",
  "volume mL: 3785.41",
  "volume tbsp: 255.99927",
  "volume pt: 8.00000423",
  "volume qt: 3.99999789",
  "volume bsh: 0.107420734",
  "energy J: 3600000",
  "energy cal: 860420.65",
  "energy kCal: 860.42065",
  "pressure psi: 14.5037681",
  "pressure inHg: 29.5299714",
  "pressure mmHg: 750.063755",
  "pressure hPa: 1000",
  "pressure kPa: 100",
  "fuel mpg: 1881.72",
  "fuel mpg: 2259.848",
  "fuel L/100km: 8",
  "info MB: 1000",
  "info GiB: 0.931322575",
  "info bit: 8e+09",
  "info KiB: 976562.5",
  "info Tb: 0.008",
  "angle rad: 1.57079633",
  "angle grad: 100",
  "angle rev: 0.25",
  "angle ʹ: 5400",
  "duration m: 90",
  "duration s: 5400",
  "duration ms: 5400000",
  "acceleration: 9.81",
  "charge C: 7200",
  "charge mAh: 2000",
  "charge kAh: 0.002",
  "current: 0.003",
  "potential: 3000000",
  "resistance: 3000000",
  "illuminance: lx ppm",
  "concentration: 0.9 1621440",
  "area m²: 4046.86",
  "area a: 40.4686",
  "area ha: 0.404686",
  "area ft²: 43560.0573",
  "area µm²: 4.04686e+15",
  "power W: 745.7",
  "power kW: 0.7457",
  "power fW: 7.457e+17",
  "power TW: 7.457e-10",
  "frequency Hz: 2000",
  "frequency nHz: 2e+12",
  "frequency µHz: 2e+09",
  "storage Zb: 8000",
  "storage YiB: 0.827180613",
  "storage Eib: 6938893.9",
  "storage PiB: 888178420",
  "storage Tib: 7.27595761e+12",
  "storage Mib: 7.62939453e+18",
  "storage Kib: 7.8125e+21",
  "storage Pb: 8e+09",
  "storage EB: 1000000",
  "cube m³: 0.764555",
  "cube af: 0.000620077048",
  "cube ML: 0.000764555",
  "cube km³: 7.64555e-10",
  "cube mi³: 1.83434501e-10",
  "cube dm³: 764.555",
  "cube mm³: 764555000",
  "cube tsp Imperial: 129161.113",
  "cube tbsp Imperial: 43053.6316",
  "cube fl oz Imperial: 26908.5387",
  "cube pt Imperial: 1345.4293",
  "cube qt Imperial: 672.715834",
  "cube metric cup Imperial: 3058.22",
  "sum: 1500.0 m | diff: 500.0 m | scaled: 3.0 km 0.25 km | cmp: true true",
  "description: 3.5 kg 72.0 °F",
  "base: m K m/s kg",
  "custom: 620.13592",
]


@_silgen_name("swl_unbehaviour_all") public func unbehaviourAll() -> Int {
  let got = unbehaviourCases()
  if got.count != expected_unbehaviour.count {
    print("unbehaviour: \(got.count) cases, \(expected_unbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_unbehaviour).enumerated() where g != e {
    print("unbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
