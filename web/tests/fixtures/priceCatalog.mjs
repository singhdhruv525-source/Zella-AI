// A pricing_catalog answer (docs/admin/PRICING_BUILD.md section 7), generated from sql/zella_pricing_v11.sql on an
// isolated database (tests/lib/build_live.sh, zella_admin_pricing_catalog without its sign in checks). Test data only:
// used by web/tests/priceList.test.mjs and answered inside the browser by the screenshot script. No internal costs.
export const priceCatalog = {
 "available": true,
 "plans": [
  {
   "code": "plan_core",
   "name": "Core",
   "tier": "core",
   "limits": {
    "texts": 400,
    "users": 2,
    "emails": 1000,
    "minutes": 200,
    "ai_voices": 2,
    "crm_contacts": 1000,
    "custom_fields": 0,
    "texts_per_day": 100,
    "automation_runs": 1000,
    "knowledge_words": 5000,
    "concurrent_calls": 2,
    "max_call_minutes": 10,
    "rollover_percent": 20,
    "locations_included": 1,
    "rollover_max_texts": 80,
    "rollover_max_emails": 200,
    "automation_packs_max": 2,
    "rollover_max_minutes": 40,
    "phone_numbers_included": 1,
    "single_automations_max": 4,
    "default_spend_cap_cents": 10000,
    "minute_packs_per_month_max": 2,
    "pack_minutes_per_month_max": 500,
    "activation_business_days_max": 3,
    "activation_business_days_min": 3
   },
   "yearly": {
    "currency": "USD",
    "amount_minor": 239000
   },
   "monthly": {
    "currency": "USD",
    "amount_minor": 23900
   },
   "overage": {
    "texts": {
     "currency": "USD",
     "amount_millicents": 5000
    },
    "emails": {
     "currency": "USD",
     "amount_millicents": 300
    },
    "minutes": {
     "currency": "USD",
     "amount_millicents": 40000
    }
   },
   "setup_fee": {
    "currency": "USD",
    "amount_minor": 19900
   },
   "priced_per_business": false,
   "rollover_applies_to": "yearly"
  },
  {
   "code": "plan_nova",
   "name": "Nova",
   "tier": "nova",
   "limits": {
    "texts": 800,
    "users": 5,
    "emails": 2500,
    "minutes": 600,
    "ai_voices": 6,
    "crm_contacts": 10000,
    "custom_fields": 20,
    "texts_per_day": 300,
    "automation_runs": 2500,
    "knowledge_words": 20000,
    "concurrent_calls": 5,
    "max_call_minutes": 10,
    "rollover_percent": 20,
    "locations_included": 1,
    "rollover_max_texts": 160,
    "rollover_max_emails": 500,
    "rollover_max_minutes": 120,
    "phone_numbers_included": 1,
    "default_spend_cap_cents": 30000,
    "recording_retention_days": 30,
    "minute_packs_per_month_max": "unlimited",
    "pack_minutes_per_month_max": 1500,
    "activation_business_days_max": 5,
    "activation_business_days_min": 5
   },
   "yearly": {
    "currency": "USD",
    "amount_minor": 499000
   },
   "monthly": {
    "currency": "USD",
    "amount_minor": 49900
   },
   "overage": {
    "texts": {
     "currency": "USD",
     "amount_millicents": 5000
    },
    "emails": {
     "currency": "USD",
     "amount_millicents": 300
    },
    "minutes": {
     "currency": "USD",
     "amount_millicents": 40000
    }
   },
   "setup_fee": {
    "currency": "USD",
    "amount_minor": 34900
   },
   "priced_per_business": false,
   "rollover_applies_to": "yearly"
  },
  {
   "code": "plan_apex",
   "name": "Apex",
   "tier": "apex",
   "limits": {
    "texts": 1750,
    "users": "unlimited",
    "emails": 5000,
    "minutes": 1750,
    "ai_voices": 12,
    "crm_contacts": 50000,
    "custom_fields": "unlimited",
    "texts_per_day": 750,
    "automation_runs": 6000,
    "knowledge_words": 50000,
    "concurrent_calls": 10,
    "max_call_minutes": 10,
    "rollover_percent": 20,
    "locations_included": 3,
    "rollover_max_texts": 350,
    "rollover_max_emails": 1000,
    "rollover_max_minutes": 350,
    "phone_numbers_included": 3,
    "default_spend_cap_cents": 60000,
    "recording_retention_days": 90,
    "minute_packs_per_month_max": "unlimited",
    "pack_minutes_per_month_max": 3000,
    "activation_business_days_max": 7,
    "activation_business_days_min": 7
   },
   "yearly": {
    "currency": "USD",
    "amount_minor": 1099000
   },
   "monthly": {
    "currency": "USD",
    "amount_minor": 109900
   },
   "overage": {
    "texts": {
     "currency": "USD",
     "amount_millicents": 5000
    },
    "emails": {
     "currency": "USD",
     "amount_millicents": 300
    },
    "minutes": {
     "currency": "USD",
     "amount_millicents": 40000
    }
   },
   "setup_fee": {
    "currency": "USD",
    "amount_minor": 79900
   },
   "priced_per_business": false,
   "rollover_applies_to": "yearly"
  },
  {
   "code": "plan_custom",
   "name": "Custom",
   "tier": "custom",
   "limits": {
    "texts": 3500,
    "users": "unlimited",
    "emails": 10000,
    "minutes": 4000,
    "ai_voices": 12,
    "crm_contacts": 100000,
    "concurrent_calls": 20,
    "max_call_minutes": 10,
    "rollover_percent": 20,
    "locations_included": 5,
    "eligibility_min_users": 10,
    "phone_numbers_included": 5,
    "eligibility_min_minutes": 3000,
    "recording_retention_days": 365,
    "eligibility_min_locations": 4,
    "activation_business_days_max": 15,
    "activation_business_days_min": 10
   },
   "yearly": null,
   "monthly": {
    "currency": "USD",
    "amount_minor": 249900
   },
   "overage": {
    "minutes": {
     "currency": "USD",
     "amount_millicents": 30000
    }
   },
   "setup_fee": {
    "currency": "USD",
    "amount_minor": 199900
   },
   "priced_per_business": true,
   "rollover_applies_to": "yearly"
  }
 ],
 "addons": [
  {
   "code": "follow_up_plus_pack",
   "kind": "automation",
   "name": "Follow-up Plus pack (6 automations)",
   "pack": null,
   "plans": {
    "apex": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 1900
     },
     "availability": "price",
     "max_quantity": null
    },
    "nova": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 1900
   },
   "billing": "monthly",
   "popular": true,
   "unit_quantity": null
  },
  {
   "code": "win_back_recall_pack",
   "kind": "automation",
   "name": "Win-back and recall pack (7 automations)",
   "pack": null,
   "plans": {
    "apex": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 2900
     },
     "availability": "price",
     "max_quantity": null
    },
    "nova": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 2900
   },
   "billing": "monthly",
   "popular": true,
   "unit_quantity": null
  },
  {
   "code": "membership_package_pack",
   "kind": "automation",
   "name": "Membership and package pack (6 automations)",
   "pack": null,
   "plans": {
    "apex": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 1900
     },
     "availability": "price",
     "max_quantity": null
    },
    "nova": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 1900
   },
   "billing": "monthly",
   "popular": false,
   "unit_quantity": null
  },
  {
   "code": "extra_industry_pack",
   "kind": "automation",
   "name": "Extra industry pack",
   "pack": null,
   "plans": {
    "apex": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 1900
     },
     "availability": "price",
     "max_quantity": null
    },
    "nova": {
     "price": {
      "currency": "USD",
      "amount_minor": 1900
     },
     "availability": "price",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 1900
   },
   "billing": "monthly",
   "popular": false,
   "unit_quantity": null
  },
  {
   "code": "single_automation",
   "kind": "automation",
   "name": "Single automation",
   "pack": null,
   "plans": {
    "apex": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 700
     },
     "availability": "price",
     "max_quantity": null
    },
    "nova": {
     "price": {
      "currency": "USD",
      "amount_minor": 700
     },
     "availability": "price",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 700
   },
   "billing": "monthly",
   "popular": false,
   "unit_quantity": null
  },
  {
   "code": "extra_custom_workflow",
   "kind": "automation",
   "name": "Extra custom workflow",
   "pack": null,
   "plans": {
    "apex": {
     "price": {
      "currency": "USD",
      "amount_minor": 4900
     },
     "availability": "price",
     "max_quantity": null
    },
    "core": {
     "price": null,
     "availability": "not_available",
     "max_quantity": null
    },
    "nova": {
     "price": null,
     "availability": "not_available",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "contract",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 4900
   },
   "billing": "monthly",
   "popular": false,
   "unit_quantity": null
  },
  {
   "code": "call_recordings",
   "kind": "service",
   "name": "Call recordings and transcripts",
   "pack": null,
   "plans": {
    "apex": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 1900
     },
     "availability": "price",
     "max_quantity": null
    },
    "nova": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 1900
   },
   "billing": "monthly",
   "popular": true,
   "unit_quantity": null
  },
  {
   "code": "recording_storage_1_year",
   "kind": "service",
   "name": "Longer recording storage (kept 1 year)",
   "pack": null,
   "plans": {
    "apex": {
     "price": {
      "currency": "USD",
      "amount_minor": 1500
     },
     "availability": "price",
     "max_quantity": null
    },
    "core": {
     "price": null,
     "availability": "not_available",
     "max_quantity": null
    },
    "nova": {
     "price": {
      "currency": "USD",
      "amount_minor": 1500
     },
     "availability": "price",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 1500
   },
   "billing": "monthly",
   "popular": false,
   "unit_quantity": null
  },
  {
   "code": "call_intelligence",
   "kind": "service",
   "name": "Call intelligence",
   "pack": null,
   "plans": {
    "apex": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 2500
     },
     "availability": "price",
     "max_quantity": null
    },
    "nova": {
     "price": {
      "currency": "USD",
      "amount_minor": 2500
     },
     "availability": "price",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "contract",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 2500
   },
   "billing": "monthly",
   "popular": true,
   "unit_quantity": null
  },
  {
   "code": "auto_knowledge_refresh",
   "kind": "service",
   "name": "Auto knowledge refresh",
   "pack": null,
   "plans": {
    "apex": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 1500
     },
     "availability": "price",
     "max_quantity": null
    },
    "nova": {
     "price": {
      "currency": "USD",
      "amount_minor": 1500
     },
     "availability": "price",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "contract",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 1500
   },
   "billing": "monthly",
   "popular": false,
   "unit_quantity": null
  },
  {
   "code": "custom_brand_voice",
   "kind": "service",
   "name": "Custom brand voice",
   "pack": null,
   "plans": {
    "apex": {
     "price": {
      "currency": "USD",
      "amount_minor": 3900
     },
     "availability": "price",
     "max_quantity": null
    },
    "core": {
     "price": null,
     "availability": "not_available",
     "max_quantity": null
    },
    "nova": {
     "price": {
      "currency": "USD",
      "amount_minor": 3900
     },
     "availability": "price",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 3900
   },
   "billing": "monthly",
   "popular": false,
   "unit_quantity": null
  },
  {
   "code": "extra_call_line",
   "kind": "service",
   "name": "Extra call line",
   "pack": null,
   "plans": {
    "apex": {
     "price": {
      "currency": "USD",
      "amount_minor": 2500
     },
     "availability": "price",
     "max_quantity": 10
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 2500
     },
     "availability": "price",
     "max_quantity": 2
    },
    "nova": {
     "price": {
      "currency": "USD",
      "amount_minor": 2500
     },
     "availability": "price",
     "max_quantity": 5
    },
    "custom": {
     "price": null,
     "availability": "contract",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 2500
   },
   "billing": "monthly",
   "popular": false,
   "unit_quantity": null
  },
  {
   "code": "advanced_spam_protection",
   "kind": "service",
   "name": "Advanced spam protection",
   "pack": null,
   "plans": {
    "apex": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 900
     },
     "availability": "price",
     "max_quantity": null
    },
    "nova": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 900
   },
   "billing": "monthly",
   "popular": false,
   "unit_quantity": null
  },
  {
   "code": "website_google_leads",
   "kind": "service",
   "name": "Website and Google leads",
   "pack": null,
   "plans": {
    "apex": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 1900
     },
     "availability": "price",
     "max_quantity": null
    },
    "nova": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "contract",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 1900
   },
   "billing": "monthly",
   "popular": true,
   "unit_quantity": null
  },
  {
   "code": "facebook_instagram_leads",
   "kind": "service",
   "name": "Facebook and Instagram leads",
   "pack": null,
   "plans": {
    "apex": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 3900
     },
     "availability": "price",
     "max_quantity": null
    },
    "nova": {
     "price": {
      "currency": "USD",
      "amount_minor": 3900
     },
     "availability": "price",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "contract",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 3900
   },
   "billing": "monthly",
   "popular": true,
   "unit_quantity": null
  },
  {
   "code": "inbound_email_assistant",
   "kind": "service",
   "name": "Inbound email assistant (up to 1,000 emails a month)",
   "pack": null,
   "plans": {
    "apex": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 3900
     },
     "availability": "price",
     "max_quantity": null
    },
    "nova": {
     "price": {
      "currency": "USD",
      "amount_minor": 3900
     },
     "availability": "price",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "contract",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 3900
   },
   "billing": "monthly",
   "popular": false,
   "unit_quantity": null
  },
  {
   "code": "online_store_connection",
   "kind": "service",
   "name": "Online store connection",
   "pack": null,
   "plans": {
    "apex": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 2900
     },
     "availability": "price",
     "max_quantity": null
    },
    "nova": {
     "price": {
      "currency": "USD",
      "amount_minor": 2900
     },
     "availability": "price",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "contract",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 2900
   },
   "billing": "monthly",
   "popular": false,
   "unit_quantity": null
  },
  {
   "code": "extra_phone_number",
   "kind": "service",
   "name": "Extra phone number",
   "pack": null,
   "plans": {
    "apex": {
     "price": {
      "currency": "USD",
      "amount_minor": 1500
     },
     "availability": "price",
     "max_quantity": 10
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 1500
     },
     "availability": "price",
     "max_quantity": 2
    },
    "nova": {
     "price": {
      "currency": "USD",
      "amount_minor": 1500
     },
     "availability": "price",
     "max_quantity": 5
    },
    "custom": {
     "price": {
      "currency": "USD",
      "amount_minor": 1500
     },
     "availability": "price",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 1500
   },
   "billing": "monthly",
   "popular": true,
   "unit_quantity": null
  },
  {
   "code": "toll_free_number",
   "kind": "service",
   "name": "Toll-free number",
   "pack": null,
   "plans": {
    "apex": {
     "price": {
      "currency": "USD",
      "amount_minor": 1900
     },
     "availability": "price",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 1900
     },
     "availability": "price",
     "max_quantity": null
    },
    "nova": {
     "price": {
      "currency": "USD",
      "amount_minor": 1900
     },
     "availability": "price",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "contract",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 1900
   },
   "billing": "monthly",
   "popular": false,
   "unit_quantity": null
  },
  {
   "code": "number_porting",
   "kind": "service",
   "name": "Keep your existing number",
   "pack": null,
   "plans": {
    "apex": {
     "price": {
      "currency": "USD",
      "amount_minor": 0
     },
     "availability": "price",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 0
     },
     "availability": "price",
     "max_quantity": null
    },
    "nova": {
     "price": {
      "currency": "USD",
      "amount_minor": 0
     },
     "availability": "price",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "contract",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 0
   },
   "billing": "monthly",
   "popular": false,
   "unit_quantity": null
  },
  {
   "code": "extra_location",
   "kind": "service",
   "name": "Extra location",
   "pack": null,
   "plans": {
    "apex": {
     "price": {
      "currency": "USD",
      "amount_minor": 3900
     },
     "availability": "price",
     "max_quantity": null
    },
    "core": {
     "price": null,
     "availability": "not_available",
     "max_quantity": null
    },
    "nova": {
     "price": {
      "currency": "USD",
      "amount_minor": 3900
     },
     "availability": "price",
     "max_quantity": 2
    },
    "custom": {
     "price": {
      "currency": "USD",
      "amount_minor": 2000
     },
     "availability": "price",
     "max_quantity": 5
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 3900
   },
   "billing": "monthly",
   "popular": false,
   "unit_quantity": null
  },
  {
   "code": "extra_user",
   "kind": "service",
   "name": "Extra user",
   "pack": null,
   "plans": {
    "apex": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 1500
     },
     "availability": "price",
     "max_quantity": 3
    },
    "nova": {
     "price": {
      "currency": "USD",
      "amount_minor": 1500
     },
     "availability": "price",
     "max_quantity": 10
    },
    "custom": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 1500
   },
   "billing": "monthly",
   "popular": true,
   "unit_quantity": null
  },
  {
   "code": "extra_synced_calendar",
   "kind": "service",
   "name": "Extra synced calendar",
   "pack": null,
   "plans": {
    "apex": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 900
     },
     "availability": "price",
     "max_quantity": 3
    },
    "nova": {
     "price": {
      "currency": "USD",
      "amount_minor": 900
     },
     "availability": "price",
     "max_quantity": 10
    },
    "custom": {
     "price": null,
     "availability": "contract",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 900
   },
   "billing": "monthly",
   "popular": false,
   "unit_quantity": null
  },
  {
   "code": "extra_crm_contacts",
   "kind": "service",
   "name": "Extra CRM contacts (10,000 more)",
   "pack": null,
   "plans": {
    "apex": {
     "price": {
      "currency": "USD",
      "amount_minor": 2500
     },
     "availability": "price",
     "max_quantity": 10
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 2500
     },
     "availability": "price",
     "max_quantity": 1
    },
    "nova": {
     "price": {
      "currency": "USD",
      "amount_minor": 2500
     },
     "availability": "price",
     "max_quantity": 4
    },
    "custom": {
     "price": null,
     "availability": "contract",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 2500
   },
   "billing": "monthly",
   "popular": false,
   "unit_quantity": 10000
  },
  {
   "code": "daily_owner_summary",
   "kind": "service",
   "name": "Daily owner summary",
   "pack": null,
   "plans": {
    "apex": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 1500
     },
     "availability": "price",
     "max_quantity": null
    },
    "nova": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "contract",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 1500
   },
   "billing": "monthly",
   "popular": false,
   "unit_quantity": null
  },
  {
   "code": "detailed_reports",
   "kind": "service",
   "name": "Detailed reports",
   "pack": null,
   "plans": {
    "apex": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 2900
     },
     "availability": "price",
     "max_quantity": null
    },
    "nova": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "included",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 2900
   },
   "billing": "monthly",
   "popular": false,
   "unit_quantity": null
  },
  {
   "code": "extra_connector",
   "kind": "service",
   "name": "Extra connector",
   "pack": null,
   "plans": {
    "apex": {
     "price": {
      "currency": "USD",
      "amount_minor": 4900
     },
     "availability": "price",
     "max_quantity": null
    },
    "core": {
     "price": null,
     "availability": "not_available",
     "max_quantity": null
    },
    "nova": {
     "price": {
      "currency": "USD",
      "amount_minor": 4900
     },
     "availability": "price",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "contract",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 4900
   },
   "billing": "monthly",
   "popular": false,
   "unit_quantity": null
  },
  {
   "code": "custom_integration",
   "kind": "service",
   "name": "Custom integration (two-way sync)",
   "pack": null,
   "plans": {
    "apex": {
     "price": {
      "currency": "USD",
      "amount_minor": 14900
     },
     "availability": "price",
     "max_quantity": null
    },
    "core": {
     "price": null,
     "availability": "not_available",
     "max_quantity": null
    },
    "nova": {
     "price": null,
     "availability": "not_available",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "contract",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 14900
   },
   "billing": "monthly",
   "popular": false,
   "unit_quantity": null
  },
  {
   "code": "minutes_100",
   "kind": "pack",
   "name": "100 minutes",
   "pack": {
    "quantity": 100,
    "resource": "minutes",
    "valid_days": 90
   },
   "plans": {
    "apex": {
     "price": {
      "currency": "USD",
      "amount_minor": 3000
     },
     "availability": "price",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 3000
     },
     "availability": "price",
     "max_quantity": null
    },
    "nova": {
     "price": {
      "currency": "USD",
      "amount_minor": 3000
     },
     "availability": "price",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "contract",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 3000
   },
   "billing": "per_pack",
   "popular": false,
   "unit_quantity": null
  },
  {
   "code": "minutes_250",
   "kind": "pack",
   "name": "250 minutes",
   "pack": {
    "quantity": 250,
    "resource": "minutes",
    "valid_days": 90
   },
   "plans": {
    "apex": {
     "price": {
      "currency": "USD",
      "amount_minor": 7000
     },
     "availability": "price",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 7000
     },
     "availability": "price",
     "max_quantity": null
    },
    "nova": {
     "price": {
      "currency": "USD",
      "amount_minor": 7000
     },
     "availability": "price",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "contract",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 7000
   },
   "billing": "per_pack",
   "popular": false,
   "unit_quantity": null
  },
  {
   "code": "minutes_500",
   "kind": "pack",
   "name": "500 minutes",
   "pack": {
    "quantity": 500,
    "resource": "minutes",
    "valid_days": 90
   },
   "plans": {
    "apex": {
     "price": {
      "currency": "USD",
      "amount_minor": 13000
     },
     "availability": "price",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 13000
     },
     "availability": "price",
     "max_quantity": null
    },
    "nova": {
     "price": {
      "currency": "USD",
      "amount_minor": 13000
     },
     "availability": "price",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "contract",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 13000
   },
   "billing": "per_pack",
   "popular": false,
   "unit_quantity": null
  },
  {
   "code": "minutes_1000",
   "kind": "pack",
   "name": "1,000 minutes",
   "pack": {
    "quantity": 1000,
    "resource": "minutes",
    "valid_days": 90
   },
   "plans": {
    "apex": {
     "price": {
      "currency": "USD",
      "amount_minor": 25000
     },
     "availability": "price",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 25000
     },
     "availability": "price",
     "max_quantity": null
    },
    "nova": {
     "price": {
      "currency": "USD",
      "amount_minor": 25000
     },
     "availability": "price",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "contract",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 25000
   },
   "billing": "per_pack",
   "popular": false,
   "unit_quantity": null
  },
  {
   "code": "texts_500",
   "kind": "pack",
   "name": "500 texts",
   "pack": {
    "quantity": 500,
    "resource": "texts",
    "valid_days": 90
   },
   "plans": {
    "apex": {
     "price": {
      "currency": "USD",
      "amount_minor": 1800
     },
     "availability": "price",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 1800
     },
     "availability": "price",
     "max_quantity": null
    },
    "nova": {
     "price": {
      "currency": "USD",
      "amount_minor": 1800
     },
     "availability": "price",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "contract",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 1800
   },
   "billing": "per_pack",
   "popular": false,
   "unit_quantity": null
  },
  {
   "code": "texts_1000",
   "kind": "pack",
   "name": "1,000 texts",
   "pack": {
    "quantity": 1000,
    "resource": "texts",
    "valid_days": 90
   },
   "plans": {
    "apex": {
     "price": {
      "currency": "USD",
      "amount_minor": 3400
     },
     "availability": "price",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 3400
     },
     "availability": "price",
     "max_quantity": null
    },
    "nova": {
     "price": {
      "currency": "USD",
      "amount_minor": 3400
     },
     "availability": "price",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "contract",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 3400
   },
   "billing": "per_pack",
   "popular": false,
   "unit_quantity": null
  },
  {
   "code": "texts_2500",
   "kind": "pack",
   "name": "2,500 texts",
   "pack": {
    "quantity": 2500,
    "resource": "texts",
    "valid_days": 90
   },
   "plans": {
    "apex": {
     "price": {
      "currency": "USD",
      "amount_minor": 8000
     },
     "availability": "price",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 8000
     },
     "availability": "price",
     "max_quantity": null
    },
    "nova": {
     "price": {
      "currency": "USD",
      "amount_minor": 8000
     },
     "availability": "price",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "contract",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 8000
   },
   "billing": "per_pack",
   "popular": false,
   "unit_quantity": null
  },
  {
   "code": "texts_5000",
   "kind": "pack",
   "name": "5,000 texts",
   "pack": {
    "quantity": 5000,
    "resource": "texts",
    "valid_days": 90
   },
   "plans": {
    "apex": {
     "price": {
      "currency": "USD",
      "amount_minor": 15000
     },
     "availability": "price",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 15000
     },
     "availability": "price",
     "max_quantity": null
    },
    "nova": {
     "price": {
      "currency": "USD",
      "amount_minor": 15000
     },
     "availability": "price",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "contract",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 15000
   },
   "billing": "per_pack",
   "popular": false,
   "unit_quantity": null
  },
  {
   "code": "emails_10000",
   "kind": "pack",
   "name": "10,000 emails",
   "pack": {
    "quantity": 10000,
    "resource": "emails",
    "valid_days": 90
   },
   "plans": {
    "apex": {
     "price": {
      "currency": "USD",
      "amount_minor": 1000
     },
     "availability": "price",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 1000
     },
     "availability": "price",
     "max_quantity": null
    },
    "nova": {
     "price": {
      "currency": "USD",
      "amount_minor": 1000
     },
     "availability": "price",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "contract",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 1000
   },
   "billing": "per_pack",
   "popular": false,
   "unit_quantity": null
  },
  {
   "code": "emails_25000",
   "kind": "pack",
   "name": "25,000 emails",
   "pack": {
    "quantity": 25000,
    "resource": "emails",
    "valid_days": 90
   },
   "plans": {
    "apex": {
     "price": {
      "currency": "USD",
      "amount_minor": 2200
     },
     "availability": "price",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 2200
     },
     "availability": "price",
     "max_quantity": null
    },
    "nova": {
     "price": {
      "currency": "USD",
      "amount_minor": 2200
     },
     "availability": "price",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "contract",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 2200
   },
   "billing": "per_pack",
   "popular": false,
   "unit_quantity": null
  },
  {
   "code": "emails_50000",
   "kind": "pack",
   "name": "50,000 emails",
   "pack": {
    "quantity": 50000,
    "resource": "emails",
    "valid_days": 90
   },
   "plans": {
    "apex": {
     "price": {
      "currency": "USD",
      "amount_minor": 4000
     },
     "availability": "price",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 4000
     },
     "availability": "price",
     "max_quantity": null
    },
    "nova": {
     "price": {
      "currency": "USD",
      "amount_minor": 4000
     },
     "availability": "price",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "contract",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 4000
   },
   "billing": "per_pack",
   "popular": false,
   "unit_quantity": null
  },
  {
   "code": "automation_runs_1000",
   "kind": "pack",
   "name": "1,000 automation runs",
   "pack": {
    "quantity": 1000,
    "resource": "automation_runs",
    "valid_days": 90
   },
   "plans": {
    "apex": {
     "price": {
      "currency": "USD",
      "amount_minor": 3500
     },
     "availability": "price",
     "max_quantity": null
    },
    "core": {
     "price": {
      "currency": "USD",
      "amount_minor": 3500
     },
     "availability": "price",
     "max_quantity": null
    },
    "nova": {
     "price": {
      "currency": "USD",
      "amount_minor": 3500
     },
     "availability": "price",
     "max_quantity": null
    },
    "custom": {
     "price": null,
     "availability": "contract",
     "max_quantity": null
    }
   },
   "price": {
    "currency": "USD",
    "amount_minor": 3500
   },
   "billing": "per_pack",
   "popular": false,
   "unit_quantity": null
  }
 ],
 "currency": "USD",
 "automations": {
  "packs": [
   {
    "code": "essentials",
    "name": "Essentials",
    "plans": {
     "apex": "included",
     "core": "included",
     "nova": "included",
     "custom": "included"
    },
    "addon_code": null,
    "automations": [
     {
      "code": "appointment_confirmation",
      "name": "Appointment confirmation"
     },
     {
      "code": "appointment_reminders",
      "name": "Appointment reminders"
     },
     {
      "code": "after_appointment_follow_up",
      "name": "After-appointment follow-up"
     },
     {
      "code": "no_show_follow_up",
      "name": "No-show follow-up"
     },
     {
      "code": "missed_call_recovery",
      "name": "Missed-call recovery"
     },
     {
      "code": "new_inquiry",
      "name": "New inquiry"
     },
     {
      "code": "inquiry_follow_up",
      "name": "Inquiry follow-up"
     },
     {
      "code": "inquiry_not_answered",
      "name": "Inquiry not answered"
     },
     {
      "code": "review_request",
      "name": "Review request"
     }
    ]
   },
   {
    "code": "follow_up_plus",
    "name": "Follow-up Plus",
    "plans": {
     "apex": "included",
     "core": "add_on",
     "nova": "included",
     "custom": "included"
    },
    "addon_code": "follow_up_plus_pack",
    "automations": [
     {
      "code": "treatment_follow_up",
      "name": "Treatment follow-up"
     },
     {
      "code": "aftercare_check_in",
      "name": "Aftercare check-in"
     },
     {
      "code": "rebooking_reminder",
      "name": "Rebooking reminder"
     },
     {
      "code": "visit_feedback_request",
      "name": "Visit feedback request"
     },
     {
      "code": "replied_inquiry_follow_up",
      "name": "Replied inquiry follow-up"
     },
     {
      "code": "request_not_handled",
      "name": "Request not handled"
     }
    ]
   },
   {
    "code": "win_back_recall",
    "name": "Win-back and recall",
    "plans": {
     "apex": "included",
     "core": "add_on",
     "nova": "included",
     "custom": "included"
    },
    "addon_code": "win_back_recall_pack",
    "automations": [
     {
      "code": "six_month_check_in",
      "name": "Six-month check-in"
     },
     {
      "code": "long_gap_check_in",
      "name": "Long-gap check-in"
     },
     {
      "code": "patient_recall",
      "name": "Patient recall"
     },
     {
      "code": "recall_due_contact",
      "name": "Recall due contact"
     },
     {
      "code": "recall_not_booked",
      "name": "Recall not booked"
     },
     {
      "code": "overdue_recall",
      "name": "Overdue recall"
     },
     {
      "code": "declined_recall_revisit",
      "name": "Declined recall revisit"
     }
    ]
   },
   {
    "code": "membership_package",
    "name": "Membership and package",
    "plans": {
     "apex": "included",
     "core": "add_on",
     "nova": "included",
     "custom": "included"
    },
    "addon_code": "membership_package_pack",
    "automations": [
     {
      "code": "membership_welcome",
      "name": "Membership welcome"
     },
     {
      "code": "membership_renewal_reminder",
      "name": "Membership renewal reminder"
     },
     {
      "code": "membership_ended",
      "name": "Membership ended"
     },
     {
      "code": "membership_paused_check_in",
      "name": "Membership paused check-in"
     },
     {
      "code": "package_expiry_reminder",
      "name": "Package expiry reminder"
     },
     {
      "code": "package_used_up",
      "name": "Package used up"
     }
    ]
   },
   {
    "code": "industry_events",
    "name": "Industry pack: Events",
    "plans": {
     "apex": "included",
     "core": "if_own_industry",
     "nova": "if_own_industry",
     "custom": "included"
    },
    "addon_code": "extra_industry_pack",
    "automations": [
     {
      "code": "event_inquiry_received",
      "name": "Event inquiry received"
     },
     {
      "code": "event_quote_chase",
      "name": "Event quote chase"
     },
     {
      "code": "event_confirmed",
      "name": "Event confirmed"
     },
     {
      "code": "event_reminder",
      "name": "Event reminder"
     },
     {
      "code": "event_thank_you",
      "name": "Event thank you"
     }
    ]
   },
   {
    "code": "industry_restaurants_walk_ins",
    "name": "Industry pack: Restaurants and walk-ins",
    "plans": {
     "apex": "included",
     "core": "if_own_industry",
     "nova": "if_own_industry",
     "custom": "included"
    },
    "addon_code": "extra_industry_pack",
    "automations": [
     {
      "code": "table_ready",
      "name": "Table ready"
     },
     {
      "code": "notified_party_not_seated",
      "name": "Notified party not seated"
     },
     {
      "code": "walk_in_waiting_too_long",
      "name": "Walk-in waiting too long"
     },
     {
      "code": "walk_in_did_not_return",
      "name": "Walk-in did not return"
     },
     {
      "code": "waitlist_update",
      "name": "Waitlist update"
     }
    ]
   },
   {
    "code": "industry_education_tours",
    "name": "Industry pack: Education and tours",
    "plans": {
     "apex": "included",
     "core": "if_own_industry",
     "nova": "if_own_industry",
     "custom": "included"
    },
    "addon_code": "extra_industry_pack",
    "automations": [
     {
      "code": "enrollment_welcome",
      "name": "Enrollment welcome"
     },
     {
      "code": "start_date_reminder",
      "name": "Start date reminder"
     },
     {
      "code": "tour_booked",
      "name": "Tour booked"
     },
     {
      "code": "tour_follow_up",
      "name": "Tour follow-up"
     },
     {
      "code": "withdrawn_follow_up",
      "name": "Withdrawn follow-up"
     }
    ]
   },
   {
    "code": "ai_call_back",
    "name": "AI call-back",
    "plans": {
     "apex": "included",
     "core": "not_available",
     "nova": "not_available",
     "custom": "included"
    },
    "addon_code": null,
    "automations": [
     {
      "code": "new_lead_callback",
      "name": "New lead callback"
     }
    ]
   }
  ],
  "total": 44
 },
 "catalog_version": "v11"
};
