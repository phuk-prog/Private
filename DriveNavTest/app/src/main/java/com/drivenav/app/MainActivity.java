package com.drivenav.app;

import android.app.Activity;
import android.graphics.Color;
import android.graphics.Typeface;
import android.os.Bundle;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;

public class MainActivity extends Activity {
    private LinearLayout root;
    private boolean afterJunction = false;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        render();
    }

    private void render() {
        root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(dp(16), dp(18), dp(16), dp(18));
        root.setBackgroundColor(Color.rgb(17, 19, 24));
        setContentView(root);

        addHeader();
        addSpacer(14);
        addLanePanel();
        addSpacer(14);
        addGuidanceCard();
        addSpacer(14);
        addMapPlaceholder();
        addSpacer(14);
        addWarningCard();
        addSpacer(14);
        addTripBar();
        addSpacer(14);
        addSimulateButton();
    }

    private void addHeader() {
        TextView distance = label(afterJunction ? "150 m" : "320 m", 24, Color.WHITE, true);
        root.addView(distance);
        TextView instruction = label(afterJunction ? "Turn left" : "Turn right towards M60", 29, Color.WHITE, true);
        root.addView(instruction);
        TextView next = label(afterJunction ? "Stay in the left lane" : "Then turn left shortly after the junction", 16, Color.rgb(190, 198, 211), false);
        next.setPadding(0, dp(4), 0, 0);
        root.addView(next);
    }

    private void addLanePanel() {
        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER);

        String[] arrows = afterJunction ? new String[]{"←", "↑"} : new String[]{"←", "↑", "↱", "↱"};
        for (int i = 0; i < arrows.length; i++) {
            TextView lane = label(arrows[i], 34, Color.WHITE, true);
            lane.setGravity(Gravity.CENTER);
            lane.setPadding(dp(8), dp(10), dp(8), dp(10));
            int bg;
            if (!afterJunction && i == 2) bg = Color.rgb(28, 116, 67);
            else if (!afterJunction && i == 3) bg = Color.rgb(69, 74, 84);
            else if (afterJunction && i == 0) bg = Color.rgb(28, 116, 67);
            else bg = Color.rgb(42, 45, 54);
            lane.setBackgroundColor(bg);
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, dp(66), 1f);
            lp.setMargins(dp(4), 0, dp(4), 0);
            row.addView(lane, lp);
        }
        root.addView(row, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));

        TextView legend = label(afterJunction ? "Use the left lane" : "Preferred lane highlighted in green", 13, Color.rgb(178, 186, 199), false);
        legend.setGravity(Gravity.CENTER);
        legend.setPadding(0, dp(8), 0, 0);
        root.addView(legend);
    }

    private void addGuidanceCard() {
        TextView card = label(
                afterJunction
                        ? "Stay in the left lane, then turn left."
                        : "Use the left of the 2 right-turn lanes, turn right towards the M60, then turn left in 150 metres.",
                17, Color.WHITE, true);
        card.setPadding(dp(14), dp(14), dp(14), dp(14));
        card.setBackgroundColor(Color.rgb(34, 37, 44));
        root.addView(card);
    }

    private void addMapPlaceholder() {
        LinearLayout map = new LinearLayout(this);
        map.setGravity(Gravity.CENTER);
        map.setBackgroundColor(Color.rgb(31, 47, 45));
        TextView t = label("NAVIGATION MAP\n(simulated route)", 20, Color.rgb(214, 237, 223), true);
        t.setGravity(Gravity.CENTER);
        map.addView(t);
        root.addView(map, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f));
    }

    private void addWarningCard() {
        TextView warning = label("⚠  Live warnings demo  •  Speed camera / hazards / closures", 15, Color.rgb(255, 225, 148), true);
        warning.setPadding(dp(12), dp(11), dp(12), dp(11));
        warning.setBackgroundColor(Color.rgb(66, 54, 27));
        root.addView(warning);
    }

    private void addTripBar() {
        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER);
        String[] items = {"ETA\n14:26", "DIST\n6.4 mi", "TIME\n18 min", "SPEED\n42 mph"};
        for (String item : items) {
            TextView t = label(item, 14, Color.WHITE, true);
            t.setGravity(Gravity.CENTER);
            row.addView(t, new LinearLayout.LayoutParams(0, dp(54), 1f));
        }
        root.addView(row);
    }

    private void addSimulateButton() {
        Button button = new Button(this);
        button.setText(afterJunction ? "Reset lane scenario" : "Simulate junction");
        button.setTextSize(17);
        button.setAllCaps(false);
        button.setOnClickListener(v -> {
            afterJunction = !afterJunction;
            render();
        });
        root.addView(button, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(54)));
    }

    private TextView label(String text, int sp, int color, boolean bold) {
        TextView v = new TextView(this);
        v.setText(text);
        v.setTextSize(sp);
        v.setTextColor(color);
        if (bold) v.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
        return v;
    }

    private void addSpacer(int dps) {
        View spacer = new View(this);
        root.addView(spacer, new LinearLayout.LayoutParams(1, dp(dps)));
    }

    private int dp(int value) {
        return Math.round(value * getResources().getDisplayMetrics().density);
    }
}
