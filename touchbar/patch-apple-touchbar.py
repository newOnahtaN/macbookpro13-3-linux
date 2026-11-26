#!/usr/bin/env python3
"""Fix four bugs in t1-touchbar's apple-touchbar.c (Apple T1 Touch Bar, MacBookPro13,x/14,x).

1. No .resume callback. apple_ibridge forwards a normal resume to drv->resume, but this driver
   only implements .reset_resume, so after hibernate (and sleep) the bar is never re-activated.
   Fix: route .resume to the existing restore code (appletb_reset_resume).

2. Unload leaves a dangling input handler. appletb_remove() only unregisters the input handler
   when the bar was active. Removed while inactive (e.g. after a resume that never re-activated
   it), the handler stays registered while the module is freed, and the next input-device
   registration oopses in input_attach_handler. Fix: track whether the handler is registered and
   always tear it down on remove/exit.

3. The resume path required a display interface. T1 has none (disp_iface.hdev stays NULL), so a
   T1 bar was never restored. Fix: accept is_t1, matching appletb_test_and_mark_active().

4. appletb_set_tb_mode() returned usb_control_msg()'s byte count (1) on success, but its caller
   only records the new mode when rc == 0. After a suspend set the mode to OFF it stayed OFF, and
   every Touch Bar key was then swallowed as KEY_UNKNOWN. Fix: return 0 on success.

Idempotent: re-running on an already patched file applies only the missing fixes.
Usage: python3 -I patch-apple-touchbar.py <apple-touchbar.c>
"""
import sys

path = sys.argv[1]
src = open(path, encoding="utf-8").read()
orig = src

def sub(old, new, where=None):
    """Replace exactly one occurrence of old (optionally only inside the text `where`)."""
    global src
    hay = where if where is not None else src
    n = hay.count(old)
    if n != 1:
        sys.exit(f"ABORT: expected 1 match, found {n}, for:\n{old}")
    if where is None:
        src = src.replace(old, new, 1)
    else:
        src = src.replace(where, where.replace(old, new, 1), 1)


T1_RESUME_OLD = """	if ((tb_dev->mode_iface.hdev && !tb_dev->mode_iface.suspended) &&
	    (tb_dev->disp_iface.hdev && !tb_dev->disp_iface.suspended)) {
"""
T1_RESUME_NEW = """	/*
	 * T1 has no display interface (disp_iface.hdev stays NULL), so requiring
	 * it here meant a T1 bar was never restored after resume. Match the
	 * activation rule in appletb_test_and_mark_active().
	 */
	if ((tb_dev->mode_iface.hdev && !tb_dev->mode_iface.suspended) &&
	    (tb_dev->is_t1 ||
	     (tb_dev->disp_iface.hdev && !tb_dev->disp_iface.suspended))) {
"""


def patch_t1_resume():
    # fix 3: the resume condition ignored T1
    if "tb_dev->is_t1 ||\n\t     (tb_dev->disp_iface.hdev" in src:
        return False
    if "!tb_dev->mode_iface.hdev || !tb_dev->mode_iface.suspended" in src:
        return False  # upstream PR #1 fixed it another way (missing interface = resumed)
    start = src.index("static int appletb_reset_resume(struct hid_device *hdev)")
    end = src.index("\n}\n", start) + 3
    sub(T1_RESUME_OLD, T1_RESUME_NEW, where=src[start:end])
    # defensive: T1 has no disp_field; tb_autopm_off is never set on T1 today
    # (appletb_set_tb_disp returns early), but never dereference NULL here.
    sub("	if (restore_autopm && tb_dev->tb_autopm_off)\n",
        "	if (restore_autopm && tb_dev->tb_autopm_off && tb_dev->disp_field)\n")
    return True


MODE_RC_MARK = "usb_control_msg() returns the byte count"


def patch_mode_rc():
    # fix 4 (symptom: every Touch Bar key KEY_UNKNOWN after a resume)
    # appletb_set_tb_mode() returns usb_control_msg()'s byte count (1) on success,
    # but the worker only accepts rc == 0, so cur_tb_mode is never updated. After
    # suspend sets cur_tb_mode = OFF it stays OFF forever, and appletb_hid_event()
    # then swallows every key as a dummy KEY_UNKNOWN wake event.
    if MODE_RC_MARK in src or "rc == 1" in src:
        return False  # already fixed (here, or by upstream PR #1)
    start = src.index("static int appletb_set_tb_mode(struct appletb_device *tb_dev,")
    end = src.index("\n}\n", start) + 3
    sub("""	kfree(buf);

	return rc;
}
""", """	kfree(buf);

	/* usb_control_msg() returns the byte count on success; callers expect 0 */
	return rc < 0 ? rc : 0;
}
""", where=src[start:end])
    return True


if "inp_handler_registered" in src:
    changed = [n for n, f in (("T1 resume condition", patch_t1_resume),
                              ("mode-set return value", patch_mode_rc)) if f()]
    if changed:
        open(path, "w", encoding="utf-8").write(src)
        print(f"PATCHED ({', '.join(changed)}) {path} ({len(src) - len(orig):+d} bytes)")
    else:
        print("ALREADY PATCHED")
    sys.exit(0)

# 1. struct field
sub("\tstruct input_handler\tinp_handler;\n",
    "\tstruct input_handler\tinp_handler;\n\tbool\t\t\tinp_handler_registered;\n")

# 2. probe: record successful registration
sub("""		rc = input_register_handler(&tb_dev->inp_handler);
		if (rc) {
			dev_err(tb_dev->log_dev,
				"Unable to register keyboard handler (%d)\\n",
				rc);
			goto mark_inactive;
		}
""", """		rc = input_register_handler(&tb_dev->inp_handler);
		if (rc) {
			dev_err(tb_dev->log_dev,
				"Unable to register keyboard handler (%d)\\n",
				rc);
			goto mark_inactive;
		}
		tb_dev->inp_handler_registered = true;
""")

# 3. probe error path
sub("""unreg_handler:
	input_unregister_handler(&tb_dev->inp_handler);
""", """unreg_handler:
	input_unregister_handler(&tb_dev->inp_handler);
	tb_dev->inp_handler_registered = false;
""")

# 4. remove: confine edits to the appletb_remove function body
start = src.index("static void appletb_remove(struct hid_device *hdev)")
end = src.index("\n}\n", start) + 3
remove_fn = src[start:end]
sub("""		input_unregister_handler(&tb_dev->inp_handler);

		cancel_delayed_work_sync(&tb_dev->tb_work);
""", """		input_unregister_handler(&tb_dev->inp_handler);
		tb_dev->inp_handler_registered = false;

		cancel_delayed_work_sync(&tb_dev->tb_work);
""", where=remove_fn)
start = src.index("static void appletb_remove(struct hid_device *hdev)")
end = src.index("\n}\n", start) + 3
remove_fn = src[start:end]
sub("""		dev_info(tb_dev->log_dev, "Touchbar deactivated\\n");
	}
""", """		dev_info(tb_dev->log_dev, "Touchbar deactivated\\n");
	} else if (tb_dev->inp_handler_registered &&
		   (hdev == tb_dev->mode_iface.hdev ||
		    hdev == tb_dev->disp_iface.hdev)) {
		/*
		 * Removed while inactive (e.g. after a resume that never
		 * re-activated the bar): still tear down what probe set up,
		 * or the input core keeps a handler pointing into freed
		 * module memory.
		 */
		if (tb_dev->mode_iface.hdev)
			sysfs_remove_group(&tb_dev->mode_iface.hdev->dev.kobj,
					   &appletb_attr_group);
		input_unregister_handler(&tb_dev->inp_handler);
		tb_dev->inp_handler_registered = false;
		cancel_delayed_work_sync(&tb_dev->tb_work);
		dev_info(tb_dev->log_dev, "Touchbar torn down while inactive\\n");
	}
""", where=remove_fn)

# 5. module exit: defensive final unregister
sub("""	hid_unregister_driver(&appletb_hid_driver);
	appletb_free_device(appletb_dev);
""", """	hid_unregister_driver(&appletb_hid_driver);
	if (appletb_dev->inp_handler_registered) {
		input_unregister_handler(&appletb_dev->inp_handler);
		appletb_dev->inp_handler_registered = false;
	}
	appletb_free_device(appletb_dev);
""")

# 6. the missing .resume (skip if upstream already has one, e.g. PR #1)
if ".resume = appletb_reset_resume," not in src:
    sub("""	.suspend = appletb_suspend,
	.reset_resume = appletb_reset_resume,
""", """	.suspend = appletb_suspend,
	.resume = appletb_reset_resume,
	.reset_resume = appletb_reset_resume,
""")

patch_t1_resume()
patch_mode_rc()

open(path, "w", encoding="utf-8").write(src)
print(f"PATCHED {path} ({len(src) - len(orig):+d} bytes)")
