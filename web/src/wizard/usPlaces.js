// Create a business, step 1: the United States only at launch (BIZ-8; owner-approved mock-up, 14 Dec 2026). Only US
// choices are offered for country, time zone and state. A value saved before that isn't in the list is offered too,
// first, so opening an older business never blanks or changes what it holds.

const ZONES = [
  ["America/New_York", "Eastern (New York)"],
  ["America/Chicago", "Central (Chicago)"],
  ["America/Denver", "Mountain (Denver)"],
  ["America/Phoenix", "Mountain, no daylight saving (Arizona)"],
  ["America/Los_Angeles", "Pacific (Los Angeles)"],
  ["America/Anchorage", "Alaska (Anchorage)"],
  ["America/Adak", "Hawaii-Aleutian (Adak, Alaska)"],
  ["Pacific/Honolulu", "Hawaii (Honolulu)"],
];

const STATES = [
  ["AL", "Alabama"], ["AK", "Alaska"], ["AZ", "Arizona"], ["AR", "Arkansas"], ["CA", "California"],
  ["CO", "Colorado"], ["CT", "Connecticut"], ["DE", "Delaware"], ["DC", "District of Columbia"], ["FL", "Florida"],
  ["GA", "Georgia"], ["HI", "Hawaii"], ["ID", "Idaho"], ["IL", "Illinois"], ["IN", "Indiana"], ["IA", "Iowa"],
  ["KS", "Kansas"], ["KY", "Kentucky"], ["LA", "Louisiana"], ["ME", "Maine"], ["MD", "Maryland"],
  ["MA", "Massachusetts"], ["MI", "Michigan"], ["MN", "Minnesota"], ["MS", "Mississippi"], ["MO", "Missouri"],
  ["MT", "Montana"], ["NE", "Nebraska"], ["NV", "Nevada"], ["NH", "New Hampshire"], ["NJ", "New Jersey"],
  ["NM", "New Mexico"], ["NY", "New York"], ["NC", "North Carolina"], ["ND", "North Dakota"], ["OH", "Ohio"],
  ["OK", "Oklahoma"], ["OR", "Oregon"], ["PA", "Pennsylvania"], ["RI", "Rhode Island"], ["SC", "South Carolina"],
  ["SD", "South Dakota"], ["TN", "Tennessee"], ["TX", "Texas"], ["UT", "Utah"], ["VT", "Vermont"],
  ["VA", "Virginia"], ["WA", "Washington"], ["WV", "West Virginia"], ["WI", "Wisconsin"], ["WY", "Wyoming"],
];

const savedBefore = (v) => `${v} (saved before)`;

export function usTimeZones(saved) {
  const list = ZONES.map(([zone, label]) => ({ zone, label }));
  const v = String(saved ?? "").trim();
  return v && !ZONES.some(([z]) => z === v) ? [{ zone: v, label: savedBefore(v) }, ...list] : list;
}

export function usStates(saved) {
  const list = STATES.map(([code, name]) => ({ code, name }));
  const v = String(saved ?? "").trim();
  return v && !STATES.some(([c]) => c === v.toUpperCase()) ? [{ code: v, name: v }, ...list] : list;
}

// the state a saved value means: a code in any case becomes the code the list uses
export function stateCode(saved) {
  const v = String(saved ?? "").trim();
  return STATES.some(([c]) => c === v.toUpperCase()) ? v.toUpperCase() : v;
}

export function usCountries(saved) {
  const v = String(saved ?? "").trim();
  return v && v !== "US" ? [["US", "United States"], [v, savedBefore(v)]] : [["US", "United States"]];
}
