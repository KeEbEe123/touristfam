const express = require("express");
const bodyParser = require("body-parser");

const app = express();
const PORT = process.env.PORT || 3000;

// Middleware
app.use(bodyParser.json());

// SOS endpoint
app.post("/api/sos", (req, res) => {
  console.log("🚨 SOS received:", req.body);
  res.status(200).json({ message: "SOS received", data: req.body });
});

// Health check
app.get("/", (req, res) => {
  res.send("✅ SOS Relay Server Running");
});

app.listen(PORT, () => {
  console.log(`Server running on http://localhost:${PORT}`);
});
