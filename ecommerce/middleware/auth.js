const jwt = require("jsonwebtoken");

const verifyToken = (req, res, next) => {
  const authHeader = req.headers.authorization;
  const match = /^Bearer ([^\s]+)$/i.exec(authHeader || "");

  if (!match) {
    return res.status(401).json({ success: false, message: "Access denied. Valid token required." });
  }

  let decoded;

  try {
    decoded = jwt.verify(match[1], process.env.JWT_SECRET, { algorithms: ["HS256"] });
  } catch (err) {
    return res.status(401).json({ success: false, message: "Invalid or expired token." });
  }

  if (!Number.isInteger(decoded?.id) || decoded.id <= 0) {
    return res.status(401).json({ success: false, message: "Invalid member identity." });
  }

  req.user = decoded;

  next();
};

const verifyAdmin = (req, res, next) => {
  if (!req.user || req.user.role !== 1) {
    return res.status(403).json({ success: false, message: "Access denied. Admins only." });
  }
  next();
};

module.exports = { verifyToken, verifyAdmin };