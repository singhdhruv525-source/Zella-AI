// The one list of words a customer can text to stop, and to start again (NN-8, COM-4). These are Telnyx's reserved
// opt-out words. The stop rule on a business's own messaging profile replaces Telnyx's built-in one for its country, so
// a word missing there would do nothing at Telnyx: providers.ts sends exactly this list. Our own database decides a
// text the same way (public.zella_sms_stop_keyword, sql/zella_sms_stop_words.sql); tests/sms_stop_words/run.sh reads
// this file and checks that the two agree.
export const STOP_WORDS = ["STOP", "STOPALL", "STOP ALL", "UNSUBSCRIBE", "CANCEL", "END", "QUIT", "REVOKE", "OPT OUT", "OPTOUT", "OPT-OUT"];
export const START_WORDS = ["START", "UNSTOP"];
