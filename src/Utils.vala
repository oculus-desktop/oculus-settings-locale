/* Copyright 2011-2022 elementary, Inc. (https://elementary.io)
*
* This program is free software: you can redistribute it
* and/or modify it under the terms of the GNU Lesser General Public License as
* published by the Free Software Foundation, either version 3 of the
* License, or (at your option) any later version.
*
* This program is distributed in the hope that it will be
* useful, but WITHOUT ANY WARRANTY; without even the implied warranty of
* MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU General
* Public License for more details.
*
* You should have received a copy of the GNU General Public License along
* with this program. If not, see http://www.gnu.org/licenses/.
*/

namespace SwitchboardPlugLocale {
    public class Utils : Object {
        private static Gee.ArrayList<string> installed_languages;
        private static Gee.ArrayList<string> installed_locales;
        private static Gee.HashMap<string, string> default_regions;

        public static void init () {
            installed_locales = new Gee.ArrayList<string> ();
            default_regions = new Gee.HashMap<string, string> ();
        }

        public static Gee.ArrayList<string>? get_installed_languages () {
            if (installed_languages != null) {
                return installed_languages;
            }

            installed_languages = new Gee.ArrayList<string>.wrap (Gnome.Languages.get_all_locales ());

            return installed_languages;
        }

        /*
         * Preferred default locale per language when a language has several installed regions.
         * Languages not listed here default to the locale whose region matches the language code
         * (e.g. de_DE, fr_FR), then to the first installed locale for that language.
         */
        private const string[] PREFERRED_REGIONS = {
            "en_US", "pt_BR", "zh_CN", "ar_EG", "bn_BD", "ms_MY", "ur_PK", "sr_RS", "ta_IN", "te_IN"
        };

        public static async Gee.HashMap<string, string>? get_default_regions () {
            if (default_regions.size > 0) {
                return default_regions;
            }

            default_regions = new Gee.HashMap<string, string> ();

            var languages = get_installed_languages ();
            foreach (unowned var preferred in PREFERRED_REGIONS) {
                var language_code = preferred.split ("_")[0];
                foreach (var locale in languages) {
                    if (locale.has_prefix (preferred)) {
                        default_regions[language_code] = preferred;
                        break;
                    }
                }
            }

            foreach (var locale in languages) {
                string? language_code;
                string? country_code;
                if (!Gnome.Languages.parse_locale (locale, out language_code, out country_code, null, null)) {
                    continue;
                }

                if (language_code == null || country_code == null || default_regions.has_key (language_code)) {
                    continue;
                }

                if (country_code.down () == language_code) {
                    default_regions[language_code] = "%s_%s".printf (language_code, country_code);
                }
            }

            return default_regions;
        }

        public static Gee.HashSet<string> get_locales_for_language_code (string language) {
            Gee.HashSet<string> locales = new Gee.HashSet<string> ();
            foreach (string locale in get_installed_languages ()) {
                string code;
                if (!Gnome.Languages.parse_locale (locale, out code, null, null, null)) {
                    continue;
                }

                if (code == language) {
                    locales.add (locale);
                }
            }

            return locales;
        }

        public static string translate_language (string lang) {
            Intl.textdomain ("iso_639");
            var lang_name = dgettext ("iso_639", lang);
            lang_name = dgettext ("iso_639_3", lang);

            return lang_name;
        }

        public static string translate_country (string country) {
            Intl.textdomain ("iso_3166");
            return dgettext ("iso_3166", country);
        }

        public static string translate (string locale, string? translation) {
            var current_language = Environment.get_variable ("LANGUAGE");
            if (translation == null) {
                Environment.set_variable ("LANGUAGE", locale, true);
            } else {
                Environment.set_variable ("LANGUAGE", translation, true);
            }

            var lang_name = translate_language (Gnome.Languages.get_language_from_locale (locale, null));

            if (current_language != null) {
                Environment.set_variable ("LANGUAGE", current_language, true);
            } else {
                Environment.unset_variable ("LANGUAGE");
            }

            return lang_name;
        }

        public static string translate_region (string locale, string region, string? translation) {
            var current_language = Environment.get_variable ("LANGUAGE");
            if (translation == null) {
                Environment.set_variable ("LANGUAGE", locale, true);
            } else {
                Environment.set_variable ("LANGUAGE", translation, true);
            }

            string region_name = region;

            if (region.length == 2) {
                region_name = translate_country (Gnome.Languages.get_country_from_code (region, null));
            }

            if (current_language != null) {
                Environment.set_variable ("LANGUAGE", current_language, true);
            } else {
                Environment.unset_variable ("LANGUAGE");
            }

            return region_name;
        }

        static Utils? instance = null;

        public static Utils get_default () {
            if (instance == null) {
                instance = new Utils ();
            }
            return instance;
        }
    }
}
